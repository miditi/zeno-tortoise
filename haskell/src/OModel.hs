{-# LANGUAGE ForeignFunctionInterface #-}
{-# LANGUAGE BangPatterns #-}
module OModel where

import Data.Int (Int64)
import Data.List (foldl')
import qualified Data.IntMap.Strict as IM
import qualified Data.Sequence as Seq
import Data.Sequence (ViewL(..))
import Foreign.C.Types (CInt(..), CLLong(..))
import Foreign.Ptr (Ptr)
import Foreign.Storable (poke)
import Foreign.Marshal.Array (peekArray, pokeArray)

-- ═══════════════════════ 纯函数核（无 IO、无随机、无浮点、无概率） ═══════════════════════

-- 域声明：状态码 0 基，与 Idris OModel.OStatus 完全一致
--   0 = Empty (∅ 未标定)，1 = RealS (已定值)，2 = Deferred (保留接口位未回锚)，3 = FailS (⊥ 冲突)
sEmpty, sReal, sDeferred, sFail :: Int
sEmpty = 0
sReal = 1
sDeferred = 2
sFail = 3

validStatus :: Int -> Bool
validStatus s = s >= 0 && s <= 3

-- 与 Idris OModel.meet、Zig om_z_is_prime/MEET_TABLE 完全同源的 4×4 表
meetPure :: Int -> Int -> Maybe Int
meetPure a b
  | not (validStatus a && validStatus b) = Nothing
  | otherwise = Just (meetTable !! (a * 4 + b))
  where
    meetTable :: [Int]
    meetTable =
      [ 0, 0, 0, 3  -- Empty 行
      , 0, 1, 2, 3  -- RealS 行
      , 0, 2, 2, 3  -- Deferred 行
      , 3, 3, 3, 3  -- FailS 行
      ]

-- 差值有向边：b - a = k（继承 O17-4 PotGraph 语义，用 Integer 精确算，不溢出）
data DEdge = DEdge Int Int Integer
  deriving (Show, Eq)

data DiffResult = DiffResult
  { drStatus :: Int          -- sReal / sEmpty / sFail
  , drVal    :: Maybe Int64  -- 仅 drStatus == sReal 时为 Just，其余 Nothing（绝不给 Just 0 冒充）
  , drAux    :: Int          -- sReal 时为访问节点数；sEmpty 时为目标坐标；sFail 时为 witness 边号
  } deriving (Show, Eq)

deriveDiffPure :: Int -> Int -> [DEdge] -> Int -> Int -> DiffResult
deriveDiffPure n m es qs qt
  | n < 1 || m /= length es || qs < 0 || qs >= n || qt < 0 || qt >= n =
      DiffResult sFail Nothing (-2)  -- 参数域外由 FFI 包装层先拦，这里兜底
  | otherwise =
      let adj = buildAdj es
          pots0 = IM.singleton qs (0 :: Integer)
          q0 = Seq.singleton qs
      in go adj pots0 q0 False Nothing
  where
    fitsI64 x = x >= toInteger (minBound :: Int64) && x <= toInteger (maxBound :: Int64)

    -- B2 邻接索引（建表 O(m log V)，零排序比较、零 O(d²) 拼接）：
    -- DEdge a b k 断言 pot(b) - pot(a) = k；节点 a 收 (b, k, idx)，节点 b（b /= a 时）收 (a, -k, idx)。
    -- 用 foldr 自高 idx 向低 idx 逐个 prepend 单元素列表，数学归纳保证每个节点的邻边列表
    -- 严格按原始边下标 idx 递增排列；自环 a == b 只插入一次，与原版单次扫描语义逐字等价。
    buildAdj :: [DEdge] -> IM.IntMap [(Int, Integer, Int)]
    buildAdj xs = foldr addEdge IM.empty (zip [0 ..] xs)
      where
        addEdge (idx, DEdge a b k) acc
          | a == b    = IM.insertWith prependNew a [(b, k, idx)] acc
          | otherwise =
              let acc1 = IM.insertWith prependNew a [(b, k, idx)] acc
              in IM.insertWith prependNew b [(a, negate k, idx)] acc1
        prependNew newOnes oldOnes = newOnes ++ oldOnes  -- newOnes 恒为单元素 [item]，故即 item : oldOnes，O(1) 头插

    -- B3/B4 展开与终局裁决：严格 FIFO 队列（Seq）+ 严格尾递归 + pots 键唯一（IntMap Integer 无界精确势值）。
    -- 冲突后不短路：bad=True 后新发现节点仍照常入表入队，与原版完全一致。
    go :: IM.IntMap [(Int, Integer, Int)] -> IM.IntMap Integer -> Seq.Seq Int -> Bool -> Maybe Int -> DiffResult
    go !adj !ps !q !bad wit =
      case Seq.viewl q of
        Seq.EmptyL -> finish bad wit ps
        u :< qRest ->
          let pu = case IM.lookup u ps of
                     Just v  -> v
                     Nothing -> 0  -- 队列内元素必已入表，不可达兜底保持全函数性
              (!bad', wit', !ps', !q') =
                foldl' (stepOne pu) (bad, wit, ps, qRest) (IM.findWithDefault [] u adj)
          in go adj ps' q' bad' wit'

    stepOne pu (!b, !wit, !ps, !qq) (!v, w, !idx) =
      let !want = pu + w
      in case IM.lookup v ps of
           Nothing ->
             let !ps' = IM.insert v want ps
             in (b, wit, ps', qq Seq.|> v)
           Just old
             | old == want -> (b, wit, ps, qq)
             | otherwise   ->
                 let !wit' = case wit of Nothing -> Just idx; Just _ -> wit
                 in (True, wit', ps, qq)

    finish :: Bool -> Maybe Int -> IM.IntMap Integer -> DiffResult
    finish bad wit !ps
      | bad = DiffResult sFail Nothing (maybe (-1) id wit)
      | otherwise = case IM.lookup qt ps of
          Just pv | fitsI64 pv -> DiffResult sReal (Just (fromInteger pv)) (IM.size ps)
                  | otherwise  -> DiffResult sFail Nothing (-99)  -- Int64 溢出保护，判 ⊥ 不静默截断
          Nothing -> DiffResult sEmpty Nothing qt

-- 双账对账（继承 O17-5 DualBook：孤证不给真；两 Real 不等判 ⊥；⊥ 吸收；其余走 meet 格律）
-- 返回 (status, Maybe 值, 原因码：1=双证一致, 2=双证冲突, 3=孤证或保留位未齐, 4=某册⊥)
reconcilePure :: Int -> Integer -> Int -> Integer -> (Int, Maybe Int64, Int)
reconcilePure sa va sb vb
  | not (validStatus sa && validStatus sb) = (sFail, Nothing, -2)
  | sa == sFail || sb == sFail = (sFail, Nothing, 4)
  | sa == sReal && sb == sReal =
      if va == vb
        then (sReal, Just (fromInteger va), 1)
        else (sFail, Nothing, 2)
  | otherwise =
      let m = case meetPure sa sb of Just x -> x; Nothing -> sFail
      in (m, Nothing, 3)

-- 关系符号套用：单轮闭包推导
-- 输入：当前符号关系三元组列表 [(src, rel, dst)]、复合规则表 [(r1, r2, rOut)]
-- 复合律：存在 (x, r1, y) 与 (y, r2, z)，且规则 (r1, r2, rOut)，则推出新关系 (x, rOut, z)
-- 输出：(新三元组列表（按字典序稳定排序、去重、不含原已存在关系）, 对应每条新边的 (母边下标1, 母边下标2) 列表)
applyRulesPure :: [(Int, Int, Int)] -> [(Int, Int, Int)] -> ([(Int, Int, Int)], [(Int, Int)])
applyRulesPure es rules =
  let raw = concatMap genRule (zip [0 .. length rules - 1] rules)
      uniq = dedupKeepFirst raw
      fresh = filter (\(t, _) -> not (t `elem` es)) uniq
      sorted = sortByTriple fresh
  in (map fst sorted, map snd sorted)
  where
    genRule (_, (r1, r2, rOut)) =
      [ ((x, rOut, z), (i, k))
      | (i, (x, ra, y)) <- zip [0 .. length es - 1] es
      , ra == r1
      , (k, (x2, rb, z)) <- zip [0 .. length es - 1] es
      , x2 == y && rb == r2
      ]
    dedupKeepFirst [] = []
    dedupKeepFirst ((t, w) : xs) = (t, w) : dedupKeepFirst (filter (\(t2, _) -> t2 /= t) xs)
    sortByTriple = insertionSort

insertionSort :: [((Int, Int, Int), (Int, Int))] -> [((Int, Int, Int), (Int, Int))]
insertionSort = foldr insertItem []
  where
    keyOf ((a, b, c), _) = (a, b, c)
    insertItem x [] = [x]
    insertItem x (y : ys)
      | keyOf x <= keyOf y = x : y : ys
      | otherwise          = y : insertItem x ys

-- 结构对齐误差（替代概率 loss）：
-- 输入每条样本的推演状态 st[i] 与预测值 val[i]、目标真值 target[i]
-- 返回 (aligned, voidCount, deferCount, failCount, totalStatus, Maybe totalErr, firstOpenIdx)
-- 铁律：totalErr 只有在 void==0 && defer==0 && fail==0（全部 Real）时才给出 Just；
--       其中 mismatchAbsSum 只累加 st==1 的样本误差，∅ 永远不进求和、不当 0 误差。
structLossPure :: [Int] -> [Integer] -> [Integer] -> (Int, Int, Int, Int, Int, Maybe Int64, Int)
structLossPure sts vals tars
  | length sts /= length vals || length sts /= length tars = (-1, 0, 0, 0, sFail, Nothing, 0)
  | any (not . validStatus) sts = (-1, 0, 0, 0, sFail, Nothing, 0)
  | otherwise =
      let (al, vo, df, fa, msum, firstOpen) =
            foldl' acc (0, 0, 0, 0, (0 :: Integer), n) (zip3 [0 .. n - 1] sts (zip vals tars))
          ts
            | fa > 0 = sFail
            | vo > 0 || df > 0 = sEmpty
            | otherwise = sReal
          tv = if ts == sReal then Just (fromInteger msum) else Nothing
      in (al, vo, df, fa, ts, tv, firstOpen)
  where
    n = length sts
    acc (al, vo, df, fa, msum, firstOpen) (i, st, (v, t)) =
      let isAligned = st == sReal && v == t
          al' = if isAligned then al + 1 else al
          vo' = if st == sEmpty then vo + 1 else vo
          df' = if st == sDeferred then df + 1 else df
          fa' = if st == sFail then fa + 1 else fa
          msum' = if st == sReal && v /= t then msum + abs (v - t) else msum
          fo' = if not isAligned && i < firstOpen then i else firstOpen
      in (al', vo', df', fa', msum', fo')

-- ═══════════════════════ C ABI 包装层（FFI 返回码：1=已执行，0=参数拒绝；状态走 outStatus） ═══════════════════════

foreign export ccall om_hs_meet :: CInt -> CInt -> Ptr CInt -> Ptr CLLong -> Ptr CInt -> IO CInt
om_hs_meet a b outStatus outVal outAux = do
  case meetPure (fromIntegral a) (fromIntegral b) of
    Nothing -> poke outAux (-2) >> return 0
    Just s  -> do
      poke outStatus (fromIntegral s)
      poke outAux 0
      -- outVal 绝不写（状态查询无数值），保留调用方哨兵
      return 1

foreign export ccall om_hs_derive_diff ::
  CInt -> CInt -> Ptr CInt -> Ptr CInt -> Ptr CLLong -> CInt -> CInt ->
  Ptr CInt -> Ptr CLLong -> Ptr CInt -> IO CInt
om_hs_derive_diff n m aPtr bPtr kPtr qs qt outStatus outVal outAux
  | n < 1 || m < 0 || qs < 0 || qt < 0 = do
      poke outAux (-2)
      return 0
  | otherwise = do
      as <- peekArray (fromIntegral m) aPtr
      bs <- peekArray (fromIntegral m) bPtr
      ks <- peekArray (fromIntegral m) kPtr
      let es = zipWith3 (\a b k -> DEdge (fromIntegral a) (fromIntegral b) (toInteger k)) as bs ks
          r  = deriveDiffPure (fromIntegral n) (fromIntegral m) es (fromIntegral qs) (fromIntegral qt)
      if drAux r == -2
        then do poke outAux (-2); return 0
        else do
          poke outStatus (fromIntegral (drStatus r))
          poke outAux (fromIntegral (drAux r))
          case drVal r of
            Just v  -> poke outVal (fromIntegral v)
            Nothing -> return ()
          return 1

foreign export ccall om_hs_reconcile ::
  CInt -> CLLong -> CInt -> CLLong ->
  Ptr CInt -> Ptr CLLong -> Ptr CInt -> IO CInt
om_hs_reconcile sa va sb vb outStatus outVal outAux = do
  let (st, mv, why) = reconcilePure (fromIntegral sa) (toInteger va) (fromIntegral sb) (toInteger vb)
  if why == -2
    then do poke outAux (-2); return 0
    else do
      poke outStatus (fromIntegral st)
      poke outAux (fromIntegral why)
      case mv of
        Just v  -> poke outVal (fromIntegral v)
        Nothing -> return ()
      return 1

foreign export ccall om_hs_apply_rules ::
  CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt ->
  CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt ->
  CInt ->
  Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt ->
  Ptr CInt -> Ptr CLLong -> Ptr CInt -> IO CInt
om_hs_apply_rules m sPtr rPtr dPtr p r1Ptr r2Ptr rOutPtr cap
                  outSPtr outRPtr outDPtr outW1Ptr outW2Ptr
                  outStatus outVal outAux
  | m < 0 || p < 0 || cap < 0 = do
      poke outAux (-2)
      return 0
  | otherwise = do
      ss <- peekArray (fromIntegral m) sPtr
      rs <- peekArray (fromIntegral m) rPtr
      ds <- peekArray (fromIntegral m) dPtr
      r1s <- peekArray (fromIntegral p) r1Ptr
      r2s <- peekArray (fromIntegral p) r2Ptr
      rOuts <- peekArray (fromIntegral p) rOutPtr
      let es = zipWith3 (\a b c -> (fromIntegral a, fromIntegral b, fromIntegral c)) ss rs ds
          rules = zipWith3 (\a b c -> (fromIntegral a, fromIntegral b, fromIntegral c)) r1s r2s rOuts
          (news, wits) = applyRulesPure es rules
          nNew = length news
          capI = fromIntegral cap
      if nNew > capI
        then do
          -- 缓冲容量不够本轮全量提交：拒绝部分写账，给 Deferred 保留位与实际所需槽数
          poke outStatus (fromIntegral sDeferred)
          poke outAux (fromIntegral nNew)
          return 1
        else do
          pokeArray outSPtr (map (fromIntegral . firstOf) news)
          pokeArray outRPtr (map (fromIntegral . secondOf) news)
          pokeArray outDPtr (map (fromIntegral . thirdOf) news)
          pokeArray outW1Ptr (map (fromIntegral . fst) wits)
          pokeArray outW2Ptr (map (fromIntegral . snd) wits)
          poke outStatus (fromIntegral sReal)
          poke outVal (fromIntegral nNew)  -- nNew=0 时是「闭包已无新增」的真 0
          poke outAux (fromIntegral capI)
          return 1
  where
    firstOf (a, _, _) = a
    secondOf (_, b, _) = b
    thirdOf (_, _, c) = c

foreign export ccall om_hs_struct_loss ::
  CInt -> Ptr CInt -> Ptr CLLong -> Ptr CLLong ->
  Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt ->
  Ptr CInt -> Ptr CLLong -> Ptr CInt -> IO CInt
om_hs_struct_loss cnt stPtr valPtr tarPtr outAl outVo outDf outFa outTotSt outTotErr outFirst = do
  let n = fromIntegral cnt
  if n < 0
    then return 0
    else do
      sts <- peekArray n stPtr
      vals <- peekArray n valPtr
      tars <- peekArray n tarPtr
      let (al, vo, df, fa, ts, mtot, firstOpen) =
            structLossPure (map fromIntegral sts) (map toInteger vals) (map toInteger tars)
      if al < 0
        then do poke outFirst (-2); return 0
        else do
          poke outAl (fromIntegral al)
          poke outVo (fromIntegral vo)
          poke outDf (fromIntegral df)
          poke outFa (fromIntegral fa)
          poke outTotSt (fromIntegral ts)
          poke outFirst (fromIntegral firstOpen)
          case mtot of
            Just v  -> poke outTotErr (fromIntegral v)
            Nothing -> return ()  -- 含 ∅ / Deferred / ⊥ 时绝不写总误差槽，保留哨兵
          return 1
