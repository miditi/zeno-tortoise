{-# LANGUAGE BangPatterns #-}
module OConverge
  ( convergeDiffPure
  , convergeDiffPureWith
  , om_hs_converge_diff
  , om_hs_converge_stats
  ) where

-- O-Converge · R2 内置推理引擎：多轮不动点收敛器（独立新模块，OModel.hs 保持 R1 原字节零改动）
--
-- 公理 RB1（加法 / 减法定义与先展开后收回）：
--   加法逻辑（生成式）= 从拳头出发摊开手掌，向外生成更多候选可能性；
--   减法逻辑（收敛式）= 先摊开手掌（完整坐标格约束空间与当前相对势值映射），再把不满足约束的赋值压回排除，直到攥成拳头；
--   关键前提：先展开（完整跑一轮前沿传播）证明状态无新增、无矛盾，才允许宣布不动点（拳头），绝不看单点已出值就提前收手。
--
-- 坐标域：只收端点 0 <= a < n 且 0 <= b < n 的格内边（与 Rust external_judge 第 373、398-403 行坐标域一致）；
--         越界端点边不属于本坐标格。越界整数标签遍历是 R1 deriveDiffPure 的专属语义，本模块不替代它。
-- maxSteps 硬域：>= 1 且为 2^k（k >= 0 整数，含 1 = 2^0）；非 2 幂或 < 1 一律判参数域外（drAux = -2，FFI rc = 0）。
-- pruneFlag 硬域：0 = 不剪枝全扫描（每轮扫全部格内原边），1 = 脏前沿主动剪枝（只展开 dirty 关联边，双 dirty 边按 u < v 去重）。
--
-- 严格 Jacobi + 单调部分映射语义：
--   pot 是相对锚点 qs 的势值映射 pot[v] = P(v) - P(qs)，锚点 qs 落 0（0 是锚点真值，不是 ∅）；
--   未标定顶点用 epoch[v] == -1 标记（-1 是标记位不是势值；未标定绝不填 0 进 pot）；
--   每轮传播只读前序轮次快照（epoch[u] >= 0 && epoch[u] < r），本轮新落值写 potVal[v] 并标 epoch[v] = r（下一轮才进快照）；
--   已标定值绝不覆写，只做一致性校验（potVal[v] == want），不等即判 ⊥ 立即停（sFail, Nothing, witness 原边下标）；
--   一轮无冲突且本轮新落值数 np == 0（因只插新键，np == 0 严格等价于 pot' == pot）→ 不动点到达，查 qt：
--     qt 已标定且 fitsI64 → sReal(Just pv) aux=已标定顶点数；超 i64 → sFail aux=-99；未标定 → sEmpty aux=qt；
--   若 used >= maxSteps 仍未不动点 → sDeferred(2) val=Nothing aux=used（预算耗尽未回锚，绝不把中间赋值冒充 Real）。

import Data.Int (Int64)
import Control.Monad.ST (ST, runST)
import Data.Array.ST (STArray, STUArray, newArray)
import Data.Array.Base (unsafeRead, unsafeWrite)
import Foreign.C.Types (CInt(..), CLLong(..))
import Foreign.Ptr (Ptr)
import Foreign.Storable (peekElemOff, poke)
import OModel (DEdge(..), DiffResult(..), sEmpty, sReal, sDeferred, sFail)

isPow2Budget :: Int -> Bool
isPow2Budget x
  | x < 1     = False
  | otherwise = go x
  where
    go 1 = True
    go y | odd y     = False
         | otherwise = go (y `div` 2)

fitsI64 :: Integer -> Bool
fitsI64 x = x >= toInteger (minBound :: Int64) && x <= toInteger (maxBound :: Int64)

-- 内部纯核：输入 flatQuads 为格内边 [(a, b, w, origIdx)]，按 origIdx 严格升序
-- 输出：(DiffResult, usedRounds, edgesChecked)
-- edgesChecked = 累计进入一致性检查的格内原边条数（prune=1 去重后候选边，prune=0 全部格内边，每轮每条原边计 1 次）
convergeDiffStatsCore :: Bool -> Int -> [(Int, Int, Integer, Int)] -> Int -> Int -> Int -> (DiffResult, Int, Int)
convergeDiffStatsCore prune n flatQuads qs qt maxSteps
  | n < 1 || qs < 0 || qs >= n || qt < 0 || qt >= n || not (isPow2Budget maxSteps) =
      (DiffResult sFail Nothing (-2), 0, 0)
  | otherwise = runST (coreST prune n (length flatQuads) flatQuads qs qt maxSteps)

newIArr :: Int -> Int -> ST s (STUArray s Int Int)
newIArr hi def = newArray (0, hi) def

newWArr :: Int -> Integer -> ST s (STArray s Int Integer)
newWArr hi def = newArray (0, hi) def

coreST :: Bool -> Int -> Int -> [(Int, Int, Integer, Int)] -> Int -> Int -> Int -> ST s (DiffResult, Int, Int)
coreST prune n mIn flatQuads qs qt maxSteps = do
  let cap = max 1 (2 * mIn)
      mCap = max 1 mIn
  deg    <- newIArr n 0
  off    <- newIArr n 0
  cursor <- newIArr n 0
  adjTo  <- newIArr cap 0
  adjW   <- newWArr cap 0
  adjIx  <- newIArr cap 0
  fa     <- newIArr mCap 0
  fb     <- newIArr mCap 0
  fw     <- newWArr mCap 0
  fixA   <- newIArr mCap 0
  potVal <- newWArr n 0
  epoch  <- newIArr n (-1)
  dirtyE <- newIArr n 0

  -- 1. 原边数组落盘 + 统计格内度（自环只挂一次）
  let loadEdges !i [] = return ()
      loadEdges !i ((a, b, w, ix) : rest) = do
        unsafeWrite fa i a
        unsafeWrite fb i b
        unsafeWrite fw i w
        unsafeWrite fixA i ix
        da <- unsafeRead deg a
        unsafeWrite deg a (da + 1)
        if b /= a
          then do
            db <- unsafeRead deg b
            unsafeWrite deg b (db + 1)
          else return ()
        loadEdges (i + 1) rest
  loadEdges 0 flatQuads

  -- 2. CSR 偏移与前序游标
  let buildOff !u
        | u >= n    = return ()
        | otherwise = do
            prev <- unsafeRead off u
            d <- unsafeRead deg u
            unsafeWrite off (u + 1) (prev + d)
            unsafeWrite cursor u prev
            buildOff (u + 1)
  buildOff 0

  -- 3. 稳定计数填充 CSR：各顶点邻边切片严格保持原始 idx 升序
  let fillCsr !i
        | i >= mIn  = return ()
        | otherwise = do
            a <- unsafeRead fa i
            b <- unsafeRead fb i
            w <- unsafeRead fw i
            ix <- unsafeRead fixA i
            pa <- unsafeRead cursor a
            unsafeWrite cursor a (pa + 1)
            unsafeWrite adjTo pa b
            unsafeWrite adjW pa w
            unsafeWrite adjIx pa ix
            if b /= a
              then do
                pb <- unsafeRead cursor b
                unsafeWrite cursor b (pb + 1)
                unsafeWrite adjTo pb a
                unsafeWrite adjW pb (negate w)
                unsafeWrite adjIx pb ix
              else return ()
            fillCsr (i + 1)
  fillCsr 0

  unsafeWrite potVal qs (0 :: Integer)
  unsafeWrite epoch qs (0 :: Int)
  unsafeWrite dirtyE qs (1 :: Int)

  -- 方向约束校验：从快照（epoch[u] ∈ [0, r)）中的 u 推向 v；不覆写已标定值，冲突返回 True
  let stepDir !r !u !v !w !acc !newPins = do
        eu <- unsafeRead epoch u
        if eu < 0 || eu >= r
          then return (False, newPins, acc)
          else do
            pu <- unsafeRead potVal u
            let !want = pu + w
            unsafeRead epoch v >>= \ev ->
              if ev == -1
                then do
                  unsafeWrite potVal v want
                  unsafeWrite epoch v r
                  unsafeWrite dirtyE v (r + 1)
                  return (False, newPins + 1, v : acc)
                else do
                  old <- unsafeRead potVal v
                  if old == want
                    then return (False, newPins, acc)
                    else return (True, newPins, acc)

  -- prune = 1 前沿扫描：每条关联 dirty 的原边每轮恰展开一次（两端均 dirty 时归较小标签端），冲突立即短路
  let sweepP !rr !us !acc !np !ec = case us of
        [] -> return (Nothing, np, reverse acc, ec)
        u : urest -> do
          e1 <- unsafeRead off u
          e2 <- unsafeRead off (u + 1)
          let goK !k !ecK !npK !accK
                | k >= e2   = return (Right (npK, accK, ecK))
                | otherwise = do
                    v <- unsafeRead adjTo k
                    dv <- unsafeRead dirtyE v
                    if dv == rr && u > v
                      then goK (k + 1) ecK npK accK
                      else do
                        w <- unsafeRead adjW k
                        ix <- unsafeRead adjIx k
                        let !ecNext = ecK + 1
                        (!cf1, !np1, !acc1) <- stepDir rr u v w accK npK
                        if cf1
                          then return (Left (ix, np1, acc1, ecNext))
                          else if u /= v
                            then do
                              (!cf2, !np2, !acc2) <- stepDir rr v u (negate w) acc1 np1
                              if cf2 then return (Left (ix, np2, acc2, ecNext)) else goK (k + 1) ecNext np2 acc2
                            else goK (k + 1) ecNext np1 acc1
          rK <- goK e1 ec np acc
          case rK of
            Left (ix, npX, accX, ecX) -> return (Just ix, npX, accX, ecX)
            Right (npX, accX, ecX)    -> sweepP rr urest accX npX ecX

  -- prune = 0 全扫描基准：每轮扫全部格内原边一次（数组 fa/fb/fw/fixA 已按原下标升序排列，公平无重复扫描）
      sweepF !rr !i !acc !np !ec
        | i >= mIn  = return (Nothing, np, [], ec)
        | otherwise = do
            a <- unsafeRead fa i
            b <- unsafeRead fb i
            w <- unsafeRead fw i
            ix <- unsafeRead fixA i
            let !ecNext = ec + 1
            (!cf1, !np1, !acc1) <- stepDir rr a b w acc np
            if cf1
              then return (Just ix, np1, acc1, ecNext)
              else if a /= b
                then do
                  (!cf2, !np2, !acc2) <- stepDir rr b a (negate w) acc1 np1
                  if cf2 then return (Just ix, np2, acc2, ecNext) else sweepF rr (i + 1) acc2 np2 ecNext
                else sweepF rr (i + 1) acc1 np1 ecNext

      finishFp !domCount = do
        eqt <- unsafeRead epoch qt
        if eqt < 0
          then return (DiffResult sEmpty Nothing qt)
          else do
            pv <- unsafeRead potVal qt
            if fitsI64 pv
              then return (DiffResult sReal (Just (fromInteger pv)) domCount)
              else return (DiffResult sFail Nothing (-99))

      goFP !used !domCount !curDirty !edgesSoFar
        | used >= maxSteps = return (DiffResult sDeferred Nothing used, used, edgesSoFar)
        | otherwise = do
            let !rr = used + 1
            (mcf, np, ndNext, ecPass) <-
              if prune then sweepP rr curDirty [] 0 0 else sweepF rr 0 [] 0 0
            let !edgesNext = edgesSoFar + ecPass
                !usedNext = used + 1
                !domNext = domCount + np
            case mcf of
              Just cfIx -> return (DiffResult sFail Nothing cfIx, usedNext, edgesNext)
              Nothing
                | np == 0 -> do
                    dr <- finishFp domNext
                    return (dr, usedNext, edgesNext)
                | otherwise -> goFP usedNext domNext ndNext edgesNext

  goFP 0 1 [qs] 0

-- 公开纯函数：前 5 参 (n, m, es, qs, qt) 与 deriveDiffPure 对齐，末尾新增预算 maxSteps（2^k 硬域）；默认开启主动剪枝
convergeDiffPure :: Int -> Int -> [DEdge] -> Int -> Int -> Int -> DiffResult
convergeDiffPure n m es qs qt maxSteps = convergeDiffPureWith True n m es qs qt maxSteps

-- 带剪枝开关的纯函数（prune=True 主动剪枝，False 不剪枝全扫描）
convergeDiffPureWith :: Bool -> Int -> Int -> [DEdge] -> Int -> Int -> Int -> DiffResult
convergeDiffPureWith prune n m es qs qt maxSteps
  | m < 0 || length es /= m = DiffResult sFail Nothing (-2)
  | otherwise =
      let flat = [ (a, b, w, ix) | (ix, DEdge a b w) <- zip [0 .. m - 1] es, a >= 0 && a < n, b >= 0 && b < n ]
          (r, _, _) = convergeDiffStatsCore prune n flat qs qt maxSteps
      in r

-- 直接从 C 数组读取格内边（仅在域门通过后调用，m < 0 等拒绝输入绝不读指针），结果按原下标严格升序
readInGrid :: Int -> Ptr CInt -> Ptr CInt -> Ptr CLLong -> Int -> IO [(Int, Int, Integer, Int)]
readInGrid m aPtr bPtr kPtr n = go 0 []
  where
    go !i !acc
      | i >= m    = return (reverse acc)
      | otherwise = do
          aC <- peekElemOff aPtr i
          bC <- peekElemOff bPtr i
          let a = fromIntegral aC :: Int
              b = fromIntegral bC :: Int
          if a >= 0 && a < n && b >= 0 && b < n
            then do
              kL <- peekElemOff kPtr i
              let w = toInteger (fromIntegral kL :: Int64)
              go (i + 1) ((a, b, w, i) : acc)
            else go (i + 1) acc

foreign export ccall om_hs_converge_diff ::
  CInt -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong ->
  CInt -> CInt -> CInt -> CInt ->
  Ptr CInt -> Ptr CLLong -> Ptr CInt -> IO CInt
om_hs_converge_diff n m aPtr bPtr kPtr qs qt maxSteps pruneFlag outStatus outVal outAux
  | n < 1 || m < 0 || qs < 0 || qt < 0
    || not (isPow2Budget (fromIntegral maxSteps))
    || pruneFlag < 0 || pruneFlag > 1 = do
      poke outAux (-2)
      return 0
  | otherwise = do
      let nI = fromIntegral n :: Int
          mI = fromIntegral m :: Int
          qsI = fromIntegral qs :: Int
          qtI = fromIntegral qt :: Int
          msI = fromIntegral maxSteps :: Int
      flat <- readInGrid mI aPtr bPtr kPtr nI
      let (r, _, _) = convergeDiffStatsCore (pruneFlag == 1) nI flat qsI qtI msI
      if drStatus r == sFail && drAux r == -2
        then do poke outAux (-2); return 0
        else do
          poke outStatus (fromIntegral (drStatus r))
          poke outAux (fromIntegral (drAux r))
          case drVal r of
            Just v  -> poke outVal (fromIntegral v)
            Nothing -> return ()
          return 1

foreign export ccall om_hs_converge_stats ::
  CInt -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong ->
  CInt -> CInt -> CInt -> CInt ->
  Ptr CInt -> Ptr CLLong -> Ptr CInt -> Ptr CLLong -> Ptr CLLong -> IO CInt
om_hs_converge_stats n m aPtr bPtr kPtr qs qt maxSteps pruneFlag outStatus outVal outAux outRounds outEdges
  | n < 1 || m < 0 || qs < 0 || qt < 0
    || not (isPow2Budget (fromIntegral maxSteps))
    || pruneFlag < 0 || pruneFlag > 1 = do
      poke outAux (-2)
      return 0
  | otherwise = do
      let nI = fromIntegral n :: Int
          mI = fromIntegral m :: Int
          qsI = fromIntegral qs :: Int
          qtI = fromIntegral qt :: Int
          msI = fromIntegral maxSteps :: Int
      flat <- readInGrid mI aPtr bPtr kPtr nI
      let (r, usedR, edgesC) = convergeDiffStatsCore (pruneFlag == 1) nI flat qsI qtI msI
      if drStatus r == sFail && drAux r == -2
        then do poke outAux (-2); return 0
        else do
          poke outStatus (fromIntegral (drStatus r))
          poke outAux (fromIntegral (drAux r))
          poke outRounds (fromIntegral usedR)
          poke outEdges (fromIntegral edgesC)
          case drVal r of
            Just v  -> poke outVal (fromIntegral v)
            Nothing -> return ()
          return 1
