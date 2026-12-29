{-# LANGUAGE ForeignFunctionInterface #-}

-- | 芝诺的龟 · 变换层（龟的神经）：Haskell 记转移账
-- 依据《矩阵空缺与势能差》：
--   第二节：四象限 2×2（确定/非确定 × 无结构/有结构）
--     Ⅰ 确定型+无结构 求解失败（朴素基线 13n+1、2^n，声明非下界定理、不覆盖 DPLL/CDCL）
--     Ⅱ 确定型+有结构 求解成功（结构批量剪枝）
--     Ⅲ 非确定型+无结构 验证成功（给定证书 w 后 R(x,w) 多项式；不含找回证书代价）
--     Ⅳ 非确定型+有结构 代价转移（总代价 = 证书生成(可能指数) + 验证(多项式)）
--   第十/十一节：守恒 = 记账，不是求和；∅ 不进 ∑ΔE 求和（锚点簿与金额账分开记）
--     转移清单恰好四种：1 象限转移、2 时空转移、3 层级/扩张转移、4 数值转移（3 与 4 互为翻转，无第五种）
-- 记账用 Int64 定点整数：双边各记一笔（来源 -amt，去向 +amt），总额精确不动（非浮点近似）。
module Lib
  ( State(..), transition, conserveEnergy, conserveEnergyC, transitionC
  , Determinism(..), StructAxis(..), TransferKind(..), Fillability(..), Transfer(..)
  , postTransfer, hsPostTransferC
  ) where

import Foreign.C.Types (CDouble(..), CInt(..), CLLong(..))
import Foreign.Ptr (Ptr)
import Foreign.Storable (peekElemOff, pokeElemOff)
import Data.Int (Int64)

-- ═══════════════════════ 兼容：四态循环与标量求和 ═══════════════════════

data State = S1 | S2 | S3 | S4
  deriving (Show, Eq)

transition :: State -> State
transition S1 = S2
transition S2 = S3
transition S3 = S4
transition S4 = S1

conserveEnergy :: [Double] -> Double
conserveEnergy = sum

stateToC :: State -> CInt
stateToC S1 = 0
stateToC S2 = 1
stateToC S3 = 2
stateToC S4 = 3

stateFromC :: CInt -> Maybe State
stateFromC 0 = Just S1
stateFromC 1 = Just S2
stateFromC 2 = Just S3
stateFromC 3 = Just S4
stateFromC _ = Nothing

conserveEnergyC :: Ptr CDouble -> CInt -> IO CDouble
conserveEnergyC ptr len = do
  let n = fromIntegral len :: Int
  xs <- mapM (peekElemOff ptr) [0 .. n - 1]
  pure (realToFrac (conserveEnergy (map realToFrac xs)))
foreign export ccall "conserveEnergyC" conserveEnergyC :: Ptr CDouble -> CInt -> IO CDouble

transitionC :: CInt -> CInt
transitionC i = case stateFromC i of
  Nothing -> -1
  Just s -> stateToC (transition s)
foreign export ccall "transitionC" transitionC :: CInt -> CInt

-- ═══════════════════════ 1. 四象限：2×2 双轴正交 ═══════════════════════

data Determinism = Det | NonDet deriving (Show, Eq)
data StructAxis = NoStructure | HasStructure deriving (Show, Eq)

-- | 返回 0=Ⅰ, 1=Ⅱ, 2=Ⅲ, 3=Ⅳ；非法轴取值返回 -1（域外，不返回 0 冒充 Ⅰ）
quadrantOfC :: CInt -> CInt -> CInt
quadrantOfC d s = case (d, s) of
  (0, 0) -> 0
  (0, 1) -> 1
  (1, 0) -> 2
  (1, 1) -> 3
  _      -> -1
foreign export ccall "hs_quadrant_of" quadrantOfC :: CInt -> CInt -> CInt

-- ═══════════════════════ 2. 四种转移（2² 完备，无第五种） ═══════════════════════

data TransferKind
  = QuadrantShift  -- 0：象限转移（Ⅰ→Ⅱ、Ⅲ→Ⅳ）
  | SpacetimeShift -- 1：时空转移（旁证、不可计算点横挪压力）
  | LevelShift     -- 2：坐标系扩张转移 / 层级转移（外定边界抬升，1 降中间层）
  | NumericShift   -- 3：数值转移（细单位内嵌 · 重标定，与 LevelShift 互为克莱因瓶翻转）
  deriving (Show, Eq, Enum, Bounded)

kindFromCInt :: CInt -> Maybe TransferKind
kindFromCInt 0 = Just QuadrantShift
kindFromCInt 1 = Just SpacetimeShift
kindFromCInt 2 = Just LevelShift
kindFromCInt 3 = Just NumericShift
kindFromCInt _ = Nothing

transferKindValidC :: CInt -> CInt
transferKindValidC k = case kindFromCInt k of
  Just _  -> 1
  Nothing -> 0
foreign export ccall "hs_transfer_kind_valid" transferKindValidC :: CInt -> CInt

-- ═══════════════════════ 3. 守恒账本：复式双边记账，∅ 不进金额求和 ═══════════════════════

data Fillability = FillableInBudget | UnfillableInBudget deriving (Show, Eq)

data Transfer = Transfer
  { tKind   :: TransferKind
  , tFrom   :: Int
  , tTo     :: Int
  , tAmount :: Int64
  , tFill   :: Fillability
  } deriving (Show, Eq)

-- | 账本 = (金额账 balances[4], 锚点登记簿 unfillable[4])
-- 金额账：每笔双边各记一笔（来源 -amt、去向 +amt），∑balances 恒等于初始 Constant。
-- 锚点登记簿：fill = UnfillableInBudget 时把 amt 记入「去向象限的不可填平锚点簿」，
--   它只记录「哪笔压力预算内填不平」的标签规模，【绝不加进 ∑balances】——
--   否则 δ 与 ∅ 重复记一笔，守恒破相（底本第十节末句）。
-- 拒绝条件（返回 Nothing，原账不动）：
--   非法象限（<0 或 >3）、第五种/越界转移 kind（类型层已排除，C 包装层拦截）、
--   负转移量、非法 fill 标志、转出后任一象限余额为负（不许透支不存在的额度）。
postTransfer :: Transfer -> ([Int64], [Int64]) -> Maybe ([Int64], [Int64])
postTransfer tr (bal, unf)
  | length bal /= 4 || length unf /= 4 = Nothing
  | tFrom tr < 0 || tFrom tr > 3        = Nothing
  | tTo tr < 0 || tTo tr > 3            = Nothing
  | tAmount tr < 0                      = Nothing
  | otherwise =
      let balDelta = [ netDelta i bal | i <- [0 .. 3] ]
          unfAfter = case tFill tr of
            FillableInBudget   -> unf
            UnfillableInBudget -> replaceAtAdd (tTo tr) (tAmount tr) unf
      in if any (< 0) balDelta || sum balDelta /= sum bal
           then Nothing
           else Just (balDelta, unfAfter)
  where
    -- 纯函数净额更新（来源减、去向加，同一象限自然抵消）
    netDelta :: Int -> [Int64] -> Int64
    netDelta i bs = old + deltaFrom + deltaTo
      where
        old       = bs !! i
        deltaFrom = if i == tFrom tr then - tAmount tr else 0
        deltaTo   = if i == tTo tr   then   tAmount tr else 0
    replaceAtAdd :: Int -> Int64 -> [Int64] -> [Int64]
    replaceAtAdd idx dv xs = [ if i == idx then x + dv else x | (i, x) <- zip [0 ..] xs ]

-- | C ABI 过账接口：
-- 返回 1 = 过账成功，写入新 balOut / unfillOut；
-- 返回 0 = 拒绝（参数域外/透支/第五种转移），balOut / unfillOut 原样拷入旧账（账不动）。
hsPostTransferC :: CInt -> CInt -> CInt -> CLLong -> CInt
                -> Ptr CLLong -> Ptr CLLong
                -> Ptr CLLong -> Ptr CLLong -> IO CInt
hsPostTransferC fromC toC kindC amtC fillC balInP unfInP balOutP unfOutP = do
  balIn  <- mapM (peekElemOff balInP)  [0 .. 3] :: IO [CLLong]
  unfIn  <- mapM (peekElemOff unfInP)  [0 .. 3] :: IO [CLLong]
  let balIn'  = map fromIntegral balIn  :: [Int64]
      unfIn'  = map fromIntegral unfIn  :: [Int64]
  case (kindFromCInt kindC, fillFromC fillC) of
    (Just k, Just f) ->
      case postTransfer (Transfer k (fromIntegral fromC) (fromIntegral toC) (fromIntegral amtC) f) (balIn', unfIn') of
        Just (balOut', unfOut') -> do
          writeArr balOutP (map fromIntegral balOut')
          writeArr unfOutP (map fromIntegral unfOut')
          pure 1
        Nothing -> reject
    _ -> reject
  where
    fillFromC :: CInt -> Maybe Fillability
    fillFromC 0 = Just FillableInBudget
    fillFromC 1 = Just UnfillableInBudget
    fillFromC _ = Nothing
    writeArr :: Ptr CLLong -> [CLLong] -> IO ()
    writeArr p xs = mapM_ (\(i, v) -> pokeElemOff p i v) (zip [0 ..] xs)
    reject = do
      mapM_ (\i -> do
        b <- peekElemOff balInP i
        u <- peekElemOff unfInP i
        pokeElemOff balOutP i b
        pokeElemOff unfOutP i u) [0 .. 3]
      pure 0
foreign export ccall "hs_post_transfer" hsPostTransferC
  :: CInt -> CInt -> CInt -> CLLong -> CInt
  -> Ptr CLLong -> Ptr CLLong
  -> Ptr CLLong -> Ptr CLLong -> IO CInt

-- | 只对金额账求和（∑ΔE 那本账），锚点登记簿不参与
sumBalancesC :: Ptr CLLong -> IO CLLong
sumBalancesC p = do
  xs <- mapM (peekElemOff p) [0 .. 3] :: IO [CLLong]
  let s = sum (map fromIntegral xs :: [Int64])
  pure (fromIntegral s)
foreign export ccall "hs_sum_balances" sumBalancesC :: Ptr CLLong -> IO CLLong

-- ═══════════════════════ 4. 四象限代价核算（精确 Integer，域外返回 -1 不填 0） ═══════════════════════

-- | Ⅰ：单次朴素验证步数 13n + 1（n >= 1，否则 -1）
q1VerifyStepsC :: CInt -> CInt
q1VerifyStepsC nC
  | n < 1     = -1
  | otherwise = fromIntegral (13 * n + 1)
  where n = toInteger nC :: Integer
foreign export ccall "hs_q1_verify_steps" q1VerifyStepsC :: CInt -> CInt

-- | Ⅰ：朴素穷举总工作量 2^n * (13n+1) 是否超预算 n^c（用 Integer 精确比较，不经过浮点）
-- 返回 1 = 超预算（预算内不可填平，交付失败）；0 = 预算内可覆盖；返回 -1 = 参数域外（n<1 或 c<1）
q1ShortfallC :: CInt -> CInt -> CInt
q1ShortfallC nC cC
  | n < 1 || c < 1 = -1
  | work > budget  = 1
  | otherwise      = 0
  where
    n = toInteger nC :: Integer
    c = toInteger cC :: Integer
    work = (2 ^ n) * (13 * n + 1)
    budget = n ^ c
foreign export ccall "hs_q1_shortfall" q1ShortfallC :: CInt -> CInt -> CInt

-- | Ⅰ：候选总数 2^n（0 <= n <= 60 可精确放入 Int64；越界返回 -1 = n/a 域外，绝不返回 0）
q1CandidatesC :: CInt -> CLLong
q1CandidatesC nC
  | n < 0 || n > 60 = -1
  | otherwise       = fromIntegral (2 ^ n :: Integer)
  where n = toInteger nC :: Integer
foreign export ccall "hs_q1_candidates" q1CandidatesC :: CInt -> CLLong

-- | Ⅱ：结构批量剪枝记账模型：局部检查把候选按 groupSize 分组，每组排除 groupSize-1 个
-- 返回剩余未排除量 ΔE' = candidates - 排除数。这是「结构提供批量排除」的记账公式，
-- 不是通用 SAT 求解器实现，也不构成下界定理。参数非法（candidates<0 或 groupSize<1）返回 -1。
batchPruneC :: CLLong -> CLLong -> CLLong
batchPruneC candC grpC
  | cand < 0 || grp < 1 = -1
  | otherwise           = fromIntegral (cand - excluded)
  where
    cand = fromIntegral candC :: Int64
    grp  = fromIntegral grpC :: Int64
    excluded = (cand `div` grp) * (grp - 1)
foreign export ccall "hs_batch_prune" batchPruneC :: CLLong -> CLLong -> CLLong

-- | Ⅲ：给定证书 w 后的验证代价 R(x,w)（wLen >= 0, unitCost >= 1 → unitCost * wLen）
-- 注意：只含「给定证书后」的代价，不含把证书找回来的代价（证书随语境蒸发，δ 无逆向边）。
verifyCostC :: CLLong -> CLLong -> CLLong
verifyCostC wlenC unitC
  | wlen < 0 || unit < 1 = -1
  | otherwise            = fromIntegral (wlen * unit)
  where
    wlen = fromIntegral wlenC :: Int64
    unit = fromIntegral unitC :: Int64
foreign export ccall "hs_verify_cost" verifyCostC :: CLLong -> CLLong -> CLLong

-- | Ⅳ：总工程代价 = 证书生成（可能指数 2^m，0<=m<=50）+ 验证（多项式 verifyCost）
-- 参数越界返回 -1（n/a 域外）。
engineeringCostC :: CInt -> CLLong -> CLLong
engineeringCostC mC vCostC
  | m < 0 || m > 50 || vCost < 0 = -1
  | otherwise = fromIntegral ((2 ^ m :: Integer) + vCost)
  where
    m = toInteger mC :: Integer
    vCost = fromIntegral vCostC :: Integer
foreign export ccall "hs_engineering_cost" engineeringCostC :: CInt -> CLLong -> CLLong
