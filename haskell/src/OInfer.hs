{-# LANGUAGE BangPatterns #-}
module OInfer
  ( SnapshotResult(..)
  , ConflictCoreResult(..)
  , batchConvergePure
  , snapshotDiffPure
  , conflictCorePure
  , om_hs_converge_batch
  , om_hs_snapshot_diff
  , om_hs_conflict_core
  ) where

-- O-Infer · R3 全域势快照、共享 CSR 批收敛与显式极小冲突核引擎
-- 纪律：独立新模块。OModel.hs（R1 原字节）与 OConverge.hs（R2 原字节）零改动、零重定义。
-- 从 OModel 只导入 DEdge / DiffResult 与四态状态码（sEmpty/sReal/sDeferred/sFail）。
-- 坐标域：只收端点满足 0 <= a < n 且 0 <= b < n 的格内原边，witness 下标保留原边数组下标 ix ∈ [0, m)。
-- 预算域：maxSteps / maxChecks 一律要求正 2 的幂（2^k, k >= 0，含 1 = 2^0），整数位运算判定，无浮点。
-- 非概率声明：本模块是整数差值约束的确定性关系推演核，不预测字符、不输出概率分布。

import Control.Monad.ST (ST, runST)
import Data.Array (Array, accumArray, array)
import Data.Array.Base (unsafeRead, unsafeWrite)
import Data.Array.IArray ((!))
import Data.Array.ST (STArray, STUArray, newArray, freeze)
import Data.Array.Unboxed (UArray)
import Data.Int (Int64)
import qualified Data.IntSet as IS
import qualified Data.List as L
import Foreign.C.Types (CInt(..), CLLong(..))
import Foreign.Ptr (Ptr)
import Foreign.Storable (peekElemOff, poke, pokeElemOff)
import OModel (DEdge(..), DiffResult(..), sEmpty, sReal, sDeferred, sFail)

-- ───────────────────────────── 基础整数与数组辅助（顶层类型签名锁死，避免 ST s 歧义） ─────────────────────────────

isPow2 :: Int -> Bool
isPow2 x
  | x < 1     = False
  | otherwise = go x
  where
    go 1 = True
    go y | odd y     = False
         | otherwise = go (y `div` 2)

fitsI64 :: Integer -> Bool
fitsI64 x = x >= toInteger (minBound :: Int64) && x <= toInteger (maxBound :: Int64)

newIArr :: Int -> Int -> Int -> ST s (STUArray s Int Int)
newIArr lo hi def = newArray (lo, hi) def

newWArr :: Int -> Int -> Integer -> ST s (STArray s Int Integer)
newWArr lo hi def = newArray (lo, hi) def

freezeI :: STUArray s Int Int -> ST s (UArray Int Int)
freezeI a = freeze a

freezeW :: STArray s Int Integer -> ST s (Array Int Integer)
freezeW a = freeze a

inGridQuads :: Int -> [DEdge] -> [(Int, Int, Integer, Int)]
inGridQuads n es =
  [ (a, b, w, ix)
  | (ix, DEdge a b w) <- zip [0 .. length es - 1] es
  , a >= 0, a < n, b >= 0, b < n
  ]

-- ───────────────────────────── 不可变 CSR 结构（一次构建，跨查询只读共享） ─────────────────────────────

data Csr = Csr
  { cN     :: !Int
  , cMIn   :: !Int
  , cOff   :: !(UArray Int Int)
  , cAdjTo :: !(UArray Int Int)
  , cAdjW  :: !(Array Int Integer)
  , cAdjIx :: !(UArray Int Int)
  , cFa    :: !(UArray Int Int)
  , cFb    :: !(UArray Int Int)
  , cFw    :: !(Array Int Integer)
  , cFix   :: !(UArray Int Int)
  }

buildCsr :: Int -> [(Int, Int, Integer, Int)] -> Csr
buildCsr n flatQuads = runST $ do
  let mIn = length flatQuads
      cap = max 1 (2 * mIn)
  off    <- newIArr 0 n 0
  deg    <- newIArr 0 n 0
  cursor <- newIArr 0 n 0
  adjTo  <- newIArr 0 (cap - 1) 0
  adjW   <- newWArr 0 (cap - 1) 0
  adjIx  <- newIArr 0 (cap - 1) 0
  fa     <- newIArr 0 (mIn - 1) 0
  fb     <- newIArr 0 (mIn - 1) 0
  fw     <- newWArr 0 (mIn - 1) 0
  fixA   <- newIArr 0 (mIn - 1) 0

  let countDeg !u = do
        d <- unsafeRead deg u
        unsafeWrite deg u (d + 1)

      loadEdges !i [] = return ()
      loadEdges !i ((a, b, w, ix) : rest) = do
        unsafeWrite fa i a
        unsafeWrite fb i b
        unsafeWrite fw i w
        unsafeWrite fixA i ix
        countDeg a
        if b /= a then countDeg b else return ()
        loadEdges (i + 1) rest

  loadEdges 0 flatQuads

  let buildOff !u
        | u >= n    = return ()
        | otherwise = do
            prev <- unsafeRead off u
            d <- unsafeRead deg u
            unsafeWrite off (u + 1) (prev + d)
            unsafeWrite cursor u prev
            buildOff (u + 1)
  buildOff 0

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

  cOff'   <- freezeI off
  cAdjTo' <- freezeI adjTo
  cAdjW'  <- freezeW adjW
  cAdjIx' <- freezeI adjIx
  cFa'    <- freezeI fa
  cFb'    <- freezeI fb
  cFw'    <- freezeW fw
  cFix'   <- freezeI fixA
  return (Csr n mIn cOff' cAdjTo' cAdjW' cAdjIx' cFa' cFb' cFw' cFix')

-- ───────────────────────────── 共享 CSR 上的 Jacobi 收敛核（每查询独立新建状态数组） ─────────────────────────────
-- 返回 (DiffResult, usedRounds, edgesChecked, 不动点时的全量已标定 (v, pot) 升序列表（仅 wantMap=True 时采集）)

queryCsr :: Bool -> Csr -> Int -> Int -> Int -> Bool -> (DiffResult, Int, Int, [(Int, Integer)])
queryCsr prune csr qs qt maxSteps wantMap
  | n < 1 || qs < 0 || qs >= n || qt < 0 || qt >= n || not (isPow2 maxSteps) =
      (DiffResult sFail Nothing (-2), 0, 0, [])
  | otherwise = runST $ do
      epoch  <- newIArr 0 (n - 1) (-1)
      potVal <- newWArr 0 (n - 1) 0
      dirtyE <- newIArr 0 (n - 1) 0
      unsafeWrite epoch qs 0
      unsafeWrite potVal qs (0 :: Integer)
      unsafeWrite dirtyE qs 1

      let stepDir !r !u !v !w !npK !accK = do
            eu <- unsafeRead epoch u
            if eu < 0 || eu >= r
              then pure (False, npK, accK)
              else do
                pu <- unsafeRead potVal u
                let !want = pu + w
                ev <- unsafeRead epoch v
                if ev == -1
                  then do
                    unsafeWrite potVal v want
                    unsafeWrite epoch v r
                    unsafeWrite dirtyE v (r + 1)
                    pure (False, npK + 1, v : accK)
                  else do
                    old <- unsafeRead potVal v
                    pure (old /= want, npK, accK)

          sweepP !rr !us !np !acc !ec = case us of
            [] -> return (Nothing, np, reverse acc, ec)
            u : urest -> do
              let offA = cOff csr
                  toA  = cAdjTo csr
                  wA   = cAdjW csr
                  ixA  = cAdjIx csr
                  e1   = offA ! u
                  e2   = offA ! (u + 1)
              let goK !k !npK !accK !ecK
                    | k >= e2   = pure (Right (npK, accK, ecK))
                    | otherwise = do
                        let v  = toA ! k
                            w  = wA ! k
                            ix = ixA ! k
                        dv <- unsafeRead dirtyE v
                        if dv == rr && u > v
                          then goK (k + 1) npK accK ecK
                          else do
                            let !ecNext = ecK + 1
                            (!cf1, !np1, !acc1) <- stepDir rr u v w npK accK
                            if cf1
                              then pure (Left (ix, ecNext))
                              else if u /= v
                                then do
                                  (!cf2, !np2, !acc2) <- stepDir rr v u (negate w) np1 acc1
                                  if cf2
                                    then pure (Left (ix, ecNext))
                                    else goK (k + 1) np2 acc2 ecNext
                                else goK (k + 1) np1 acc1 ecNext
              rK <- goK e1 np acc ec
              case rK of
                Left (ix, ecX)         -> pure (Just ix, np, [], ecX)
                Right (npX, accX, ecX) -> sweepP rr urest npX accX ecX

          sweepF !rr !i !np !ec
            | i >= cMIn csr = pure (Nothing, np, [], ec)
            | otherwise = do
                let a  = cFa csr ! i
                    b  = cFb csr ! i
                    w  = cFw csr ! i
                    ix = cFix csr ! i
                    !ecNext = ec + 1
                (!cf1, !np1, _) <- stepDir rr a b w np []
                if cf1
                  then pure (Just ix, np1, [], ecNext)
                  else if a /= b
                    then do
                      (!cf2, !np2, _) <- stepDir rr b a (negate w) np1 []
                      if cf2
                        then pure (Just ix, np2, [], ecNext)
                        else sweepF rr (i + 1) np2 ecNext
                    else sweepF rr (i + 1) np1 ecNext

          collectPinned !v
            | v >= n    = pure []
            | otherwise = do
                ev <- unsafeRead epoch v
                if ev < 0
                  then collectPinned (v + 1)
                  else do
                    pv <- unsafeRead potVal v
                    rest <- collectPinned (v + 1)
                    pure ((v, pv) : rest)

          finishFp !domCount = do
            eqt <- unsafeRead epoch qt
            if eqt < 0
              then pure (DiffResult sEmpty Nothing qt, [])
              else do
                pv <- unsafeRead potVal qt
                let dr = if fitsI64 pv
                           then DiffResult sReal (Just (fromInteger pv)) domCount
                           else DiffResult sFail Nothing (-99)
                if wantMap && drStatus dr == sReal
                  then do
                    ps <- collectPinned 0
                    pure (dr, ps)
                  else pure (dr, [])

          goFP !used !domCount !curDirty !edgesSoFar
            | used >= maxSteps = pure (DiffResult sDeferred Nothing used, used, edgesSoFar, [])
            | otherwise = do
                let !rr = used + 1
                (mcf, np, ndNext, ecPass) <-
                  if prune
                    then sweepP rr curDirty 0 [] 0
                    else sweepF rr 0 0 0
                let !edgesNext = edgesSoFar + ecPass
                    !usedNext  = used + 1
                    !domNext   = domCount + np
                case mcf of
                  Just cfIx -> pure (DiffResult sFail Nothing cfIx, usedNext, edgesNext, [])
                  Nothing
                    | np == 0   -> do
                        (dr, ps) <- finishFp domNext
                        pure (dr, usedNext, edgesNext, ps)
                    | otherwise -> goFP usedNext domNext ndNext edgesNext

      goFP 0 1 [qs] 0
  where
    n = cN csr

-- ───────────────────────────── 纯函数 API 1：同图共享 CSR 批收敛 ─────────────────────────────

batchConvergePure :: Bool -> Int -> [DEdge] -> [(Int, Int, Int)] -> [DiffResult]
batchConvergePure prune n es queries
  | n < 1     = [DiffResult sFail Nothing (-2) | _ <- queries]
  | otherwise =
      let csr = buildCsr n (inGridQuads n es)
      in [ dr | (qs, qt, ms) <- queries, let (dr, _, _, _) = queryCsr prune csr qs qt ms False ]

-- ───────────────────────────── 纯函数 API 2：全域相对势快照 ─────────────────────────────
-- spStatus 只有 1（完整快照就绪，spPairs 非空且按 v 严格升序，长度 = spAux = domCount）、
--            2（预算耗尽未不动点，spPairs=[]，spAux=已用轮数）、
--            3（可达冲突 spAux=冲突原边 ix；或任一已标定势超 i64 时 spAux=-99；域外 spAux=-2 且 spRounds=0）。
-- 快照语义中不存在 sEmpty：锚点 qs 至少自身标定为真值 0，任何合法域的不动点快照至少含 1 个顶点。

data SnapshotResult = SnapshotResult
  { spStatus :: !Int
  , spPairs  :: ![(Int, Integer)]
  , spAux    :: !Int
  , spRounds :: !Int
  }

snapshotDiffPure :: Bool -> Int -> [DEdge] -> Int -> Int -> SnapshotResult
snapshotDiffPure prune n es qs maxSteps
  | n < 1 || qs < 0 || qs >= n || not (isPow2 maxSteps) =
      SnapshotResult sFail [] (-2) 0
  | otherwise =
      let csr = buildCsr n (inGridQuads n es)
          (dr, rounds, _, pairs) = queryCsr prune csr qs qs maxSteps True
      in if drStatus dr == sDeferred
           then SnapshotResult sDeferred [] (drAux dr) rounds
           else if drStatus dr == sFail
             then SnapshotResult sFail [] (drAux dr) rounds
             else if all (fitsI64 . snd) pairs
               then SnapshotResult sReal pairs (length pairs) rounds
               else SnapshotResult sFail [] (-99) rounds

-- ───────────────────────────── 纯函数 API 3：显式 1-极小冲突核（绝不洗白 ⊥） ─────────────────────────────
-- 作用域：qs 在无向格内边意义下可达的顶点集 R(qs) 所诱导的格内原边集 E_reach（两端都在 R(qs) 内）。
-- ccStatus = sEmpty(0)：E_reach 可满足（无矛盾核），ccCore=[]，ccChecks=1。
-- ccStatus = sFail(3) ：已找到 1-极小冲突核 C（非空、严格升序原边下标 ix ∈ [0,m)），原系统依然判 ⊥！
--                       ccChecks ∈ [1, maxChecks] 为实际执行的带势一致性检查次数。
-- ccStatus = sDeferred(2)：maxChecks 预算耗尽仍未完成全扫描，不宣称极小，ccCore=[]，ccChecks=maxChecks。
-- 域外（n<1、qs 越界、maxChecks 非正 2 幂）：ccStatus=sFail, ccCore=[], ccChecks=-2。

data ConflictCoreResult = ConflictCoreResult
  { ccStatus :: !Int
  , ccCore   :: ![Int]
  , ccChecks :: !Int
  }

-- 给定原边下标子集 ixs（对应边在 edgeArr 中），判定是否存在整数势 P 使所有 P[b]-P[a]=w 成立。
-- 返回 True 表示存在矛盾（不可满足）。注意：可满足性对边子集向下封闭，故不可满足对超集单调封闭。
subsetUnsat :: Int -> Array Int (Int, Int, Integer) -> [Int] -> Bool
subsetUnsat n edgeArr ixs
  | n < 1     = False
  | otherwise = runST $ do
      let adj :: Array Int [(Int, Integer)]
          adj = accumArray (flip (:)) [] (0, n - 1) (concatMap edgesOf ixs)
      seen <- newIArr 0 (n - 1) 0
      potA <- newWArr 0 (n - 1) 0
      let visitNeighbors !pu [] = pure (False, [])
          visitNeighbors !pu ((v, w) : rest) = do
            s <- unsafeRead seen v
            if s == 0
              then do
                unsafeWrite seen v 1
                unsafeWrite potA v (pu + w)
                (bad2, more) <- visitNeighbors pu rest
                pure (bad2, v : more)
              else do
                old <- unsafeRead potA v
                if old /= pu + w
                  then pure (True, [])
                  else visitNeighbors pu rest

          drainStack [] = pure False
          drainStack (u : us) = do
            pu <- unsafeRead potA u
            (bad, fresh) <- visitNeighbors pu (adj ! u)
            if bad then pure True else drainStack (fresh ++ us)

          loopStart !s0
            | s0 >= n   = pure False
            | otherwise = do
                s <- unsafeRead seen s0
                if s /= 0
                  then loopStart (s0 + 1)
                  else do
                    unsafeWrite seen s0 1
                    unsafeWrite potA s0 (0 :: Integer)
                    bad <- drainStack [s0]
                    if bad then pure True else loopStart (s0 + 1)

      loopStart 0
  where
    edgesOf ix =
      let (a, b, w) = edgeArr ! ix
      in [(a, (b, w)), (b, (a, negate w))]

reachVertices :: Int -> Int -> [(Int, Int, Integer, Int)] -> IS.IntSet
reachVertices n qs flatAll = bfs (IS.singleton qs) [qs]
  where
    adjU :: Array Int [Int]
    adjU = accumArray (\acc x -> x : acc) [] (0, n - 1)
             (concatMap (\(a, b, _, _) -> [(a, b), (b, a)]) flatAll)
    bfs !seen [] = seen
    bfs !seen (u : rest) =
      let ns = [ v | v <- adjU ! u, not (IS.member v seen) ]
          seen' = foldr IS.insert seen ns
      in bfs seen' (rest ++ ns)

conflictCorePure :: Int -> [DEdge] -> Int -> Int -> ConflictCoreResult
conflictCorePure n es qs maxChecks
  | n < 1 || qs < 0 || qs >= n || not (isPow2 maxChecks) =
      ConflictCoreResult sFail [] (-2)
  | otherwise =
      if not (subsetUnsat n edgeArr s0)
        then ConflictCoreResult sEmpty [] 1
        else greedyDelete s0 s0 1
  where
    m = length es
    edgeArr :: Array Int (Int, Int, Integer)
    edgeArr = array (0, m - 1) [ (ix, (a, b, w)) | (ix, DEdge a b w) <- zip [0 .. m - 1] es ]
    flatAll = inGridQuads n es
    reachSet = reachVertices n qs flatAll
    s0 = [ ix | (a, _, _, ix) <- flatAll, IS.member a reachSet ]

    greedyDelete cur todo used
      | null todo         = ConflictCoreResult sFail cur used
      | used >= maxChecks = ConflictCoreResult sDeferred [] used
      | otherwise =
          let ix   = head todo
              rest = tail todo
              cand = L.delete ix cur
          in if subsetUnsat n edgeArr cand
               then greedyDelete cand rest (used + 1)
               else greedyDelete cur rest (used + 1)

-- ───────────────────────────── C ABI 导出（静态链入 omodel_haskell.dll） ─────────────────────────────

readAllEdges :: Int -> Ptr CInt -> Ptr CInt -> Ptr CLLong -> IO [DEdge]
readAllEdges m aPtr bPtr kPtr = go (m - 1) []
  where
    go !i acc
      | i < 0     = return acc
      | otherwise = do
          a <- peekElemOff aPtr i
          b <- peekElemOff bPtr i
          w <- peekElemOff kPtr i
          let ai = fromIntegral a :: Int
              bi = fromIntegral b :: Int
              wi = fromIntegral w :: Int64
          go (i - 1) (DEdge ai bi (toInteger wi) : acc)

readCIntList :: Int -> Ptr CInt -> IO [Int]
readCIntList k ptr = go (k - 1) []
  where
    go !i acc
      | i < 0     = return acc
      | otherwise = do
          x <- peekElemOff ptr i
          go (i - 1) ((fromIntegral x :: Int) : acc)

-- om_hs_converge_batch：全局域外返回 rc=0 且不写任何输出数组；qCount=0 合法空批返回 rc=1 不写数组。
-- 批内第 i 行域外：写该行 outStatus=3(sFail), outAux=-2, outRounds=0，不写该行 outVal；正常行写 status/aux/rounds，
-- 仅当 drVal=Just v 时写 outVal[i]。所有行共享同一次构建的只读 CSR。
foreign export ccall om_hs_converge_batch :: CInt -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong
  -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt -> CInt
  -> Ptr CInt -> Ptr CLLong -> Ptr CInt -> Ptr CLLong -> IO CInt

om_hs_converge_batch n m aPtr bPtr kPtr qCount qsArr qtArr msArr pruneFlag outStatusArr outValArr outAuxArr outRoundsArr
  | nI < 1 || mI < 0 || qI < 0 || pI < 0 || pI > 1 = return 0
  | qI == 0 = return 1
  | otherwise = do
      es <- readAllEdges mI aPtr bPtr kPtr
      qsL <- readCIntList qI qsArr
      qtL <- readCIntList qI qtArr
      msL <- readCIntList qI msArr
      let csr = buildCsr nI (inGridQuads nI es)
          queryList = zip3 qsL qtL msL
          results = [ queryCsr (pI == 1) csr qs qt ms False | (qs, qt, ms) <- queryList ]
          writeRow i (dr, rounds, _, _) = do
            pokeElemOff outStatusArr i (fromIntegral (drStatus dr))
            pokeElemOff outAuxArr i (fromIntegral (drAux dr))
            pokeElemOff outRoundsArr i (fromIntegral rounds)
            case drVal dr of
              Just v  -> pokeElemOff outValArr i (fromIntegral v)
              Nothing -> return ()
      mapM_ (uncurry writeRow) (zip [0 .. qI - 1] results)
      return 1
  where
    nI = fromIntegral n :: Int
    mI = fromIntegral m :: Int
    qI = fromIntegral qCount :: Int
    pI = fromIntegral pruneFlag :: Int

-- om_hs_snapshot_diff：域外 rc=0 且只写 outAux=-2；就绪写 status=1, count=N, aux=N 并填顶点与势值；
-- 非就绪（Deferred/Fail）写 status、outCount=0、aux 与 rounds，绝不往 outVertices/outVals 写任何数据。
foreign export ccall om_hs_snapshot_diff :: CInt -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong
  -> CInt -> CInt -> CInt
  -> Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong -> Ptr CInt -> Ptr CLLong -> IO CInt

om_hs_snapshot_diff n m aPtr bPtr kPtr qs maxSteps pruneFlag outStatus outCount outVertices outVals outAux outRounds
  | nI < 1 || mI < 0 || qsI < 0 || qsI >= nI || not (isPow2 msI) || pI < 0 || pI > 1 = do
      poke outAux (-2)
      return 0
  | otherwise = do
      es <- readAllEdges mI aPtr bPtr kPtr
      let sr = snapshotDiffPure (pI == 1) nI es qsI msI
      poke outStatus (fromIntegral (spStatus sr))
      poke outAux (fromIntegral (spAux sr))
      poke outRounds (fromIntegral (spRounds sr))
      if spStatus sr == sReal
        then do
          let ps = spPairs sr
              cnt = length ps
          poke outCount (fromIntegral cnt)
          writePairs 0 ps
        else poke outCount 0
      return 1
  where
    nI = fromIntegral n :: Int
    mI = fromIntegral m :: Int
    qsI = fromIntegral qs :: Int
    msI = fromIntegral maxSteps :: Int
    pI = fromIntegral pruneFlag :: Int

    writePairs _ [] = return ()
    writePairs !k ((v, pv) : rest) = do
      pokeElemOff outVertices k (fromIntegral v)
      pokeElemOff outVals k (fromIntegral pv)
      writePairs (k + 1) rest

-- om_hs_conflict_core：域外 rc=0 且只写 outAux=-2；域内写 status/outCount/aux(消耗检查次数)，
-- 仅当 ccStatus=sFail 且核非空时往 outCoreIxs 前 outCount 个槽位写升序原边下标，其余状态一律不写 outCoreIxs。
foreign export ccall om_hs_conflict_core :: CInt -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong
  -> CInt -> CInt
  -> Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt -> IO CInt

om_hs_conflict_core n m aPtr bPtr kPtr qs maxChecks outStatus outCount outCoreIxs outAux
  | nI < 1 || mI < 0 || qsI < 0 || qsI >= nI || not (isPow2 mcI) = do
      poke outAux (-2)
      return 0
  | otherwise = do
      es <- readAllEdges mI aPtr bPtr kPtr
      let cr = conflictCorePure nI es qsI mcI
          core = ccCore cr
      poke outStatus (fromIntegral (ccStatus cr))
      poke outCount (fromIntegral (length core))
      poke outAux (fromIntegral (ccChecks cr))
      writeIxs 0 core
      return 1
  where
    nI = fromIntegral n :: Int
    mI = fromIntegral m :: Int
    qsI = fromIntegral qs :: Int
    mcI = fromIntegral maxChecks :: Int

    writeIxs _ [] = return ()
    writeIxs !k (ix : rest) = do
      pokeElemOff outCoreIxs k (fromIntegral ix)
      writeIxs (k + 1) rest
