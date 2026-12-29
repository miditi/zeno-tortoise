||| 芝诺的龟 · 证明层（龟的壳）
|||
||| 依据《矩阵空缺与势能差》：
|||   - 守「∅ 不可赋 0」：IsZero VoidState 无构造子，voidNotZero 空模式消去
|||   - 「∅ 不进 ∑ΔE 求和」：LedgerScalar 只有标量构造子，VoidState 在类型上进不了求和列表
|||   - 四象限 = 2×2 双轴笛卡尔积（2² 正交完备）；转移恰好 4 种（无第 5 构造子），3 与 4 互为翻转（对合已证）
|||   - 隐藏坐标系 = 分母：Cut nmax 要求证明 1 <= d 且 d <= nmax；域外（如 N=9 时的 1/11）只能 OutOfDomain（n/a）
|||   - 克莱因瓶：PinSide 只有 OuterFixed / InnerFixed 两个构造子，「两头同时定」在该类型里写不出来
||| 本模块不依赖任何第三方包，只用 Prelude。
module Core

import public Data.Nat

-- ═══════════════════════ 1. 空缺不可赋 0（核心定理） ═══════════════════════

public export
data DeltaE : Type where
  Scalar    : Double -> DeltaE
  VoidState : DeltaE

public export
data IsZero : DeltaE -> Type where
  ZeroScalar : IsZero (Scalar 0.0)

public export
voidNotZero : IsZero VoidState -> Void
voidNotZero x impossible

-- ═══════════════════════ 2. ∅ 不进 ∑ΔE（类型层隔离金额与锚点） ═══════════════════════

||| 可入账标量：唯一能进求和列表的元素类型（没有 Void 构造子）
public export
data LedgerScalar : Type where
  MkLedgerScalar : Int -> LedgerScalar

public export
sumLedger : List LedgerScalar -> Int
sumLedger [] = 0
sumLedger (MkLedgerScalar x :: xs) = x + sumLedger xs

-- 金额账入口：给定标量 Int 列表与 ∅ 列表，金额与空缺分开记
public export
bookWithVoid : (amounts : List Int) -> (voids : List DeltaE) -> (Int, Nat)
bookWithVoid amounts voids =
  let sumAmounts = sumLedger (map MkLedgerScalar amounts)
      voidCount  = countVoid voids
  in (sumAmounts, voidCount)
  where
    countVoid : List DeltaE -> Nat
    countVoid [] = Z
    countVoid (VoidState :: xs) = S (countVoid xs)
    countVoid (Scalar _ :: xs)  = countVoid xs

-- ═══════════════════════ 3. 四象限（2×2 双轴正交，2² 完备） ═══════════════════════

public export
data Determinism = Det | NonDet

public export
data StructAxis = NoStructure | HasStructure

||| 象限 = 确定性轴 × 结构轴 的笛卡尔积（2×2 = 4，不存在第 5 种配对）
public export
Quadrant : Type
Quadrant = (Determinism, StructAxis)

public export
quadrantCode : Quadrant -> Int
quadrantCode (Det,    NoStructure)  = 0 -- Ⅰ 求解失败
quadrantCode (Det,    HasStructure) = 1 -- Ⅱ 求解成功
quadrantCode (NonDet, NoStructure)  = 2 -- Ⅲ 验证成功
quadrantCode (NonDet, HasStructure) = 3 -- Ⅳ 代价转移

public export
quadrantFromCode : Int -> Maybe Quadrant
quadrantFromCode 0 = Just (Det, NoStructure)
quadrantFromCode 1 = Just (Det, HasStructure)
quadrantFromCode 2 = Just (NonDet, NoStructure)
quadrantFromCode 3 = Just (NonDet, HasStructure)
quadrantFromCode _ = Nothing

-- ═══════════════════════ 4. 转移清单：恰好四种，3 与 4 互为翻转（对合已证） ═══════════════════════

public export
data TransferKind = QuadrantShift | SpacetimeShift | LevelShift | NumericShift

public export
kindCode : TransferKind -> Int
kindCode QuadrantShift = 0
kindCode SpacetimeShift = 1
kindCode LevelShift = 2
kindCode NumericShift = 3

public export
kindFromCode : Int -> Maybe TransferKind
kindFromCode 0 = Just QuadrantShift
kindFromCode 1 = Just SpacetimeShift
kindFromCode 2 = Just LevelShift
kindFromCode 3 = Just NumericShift
kindFromCode _ = Nothing

||| 克莱因瓶翻转：3（层级转移）与 4（数值转移）互为翻转；1、2 在翻转下不变
public export
flipKind : TransferKind -> TransferKind
flipKind LevelShift   = NumericShift
flipKind NumericShift = LevelShift
flipKind k            = k

||| 定理：翻转两次回到自身（对合性，四构造子逐一 Refl）
public export
flipInvolutive : (k : TransferKind) -> flipKind (flipKind k) = k
flipInvolutive QuadrantShift  = Refl
flipInvolutive SpacetimeShift = Refl
flipInvolutive LevelShift     = Refl
flipInvolutive NumericShift   = Refl

-- ═══════════════════════ 5. 隐藏坐标系 = 分母：域内 k/N 与域外 n/a ═══════════════════════

||| 可落刀的有理刻度：必须证明分母 d >= 1 且 d <= 当前层分母上限 nmax
public export
data Cut : (nmax : Nat) -> Type where
  MkCut : (k : Nat) -> (d : Nat) -> {auto pos : LTE 1 d} -> {auto inScope : LTE d nmax} -> Cut nmax

||| 刻度判定结果：在域内（带证明）或域外（保留 k/d 坐标作锚，不赋数值 0）
public export
data ScopedCut : (nmax : Nat) -> Type where
  InDomain    : Cut nmax -> ScopedCut nmax
  OutOfDomain : (k : Nat) -> (d : Nat) -> ScopedCut nmax

public export
scopeCut : (nmax : Nat) -> (k : Nat) -> (d : Nat) -> ScopedCut nmax
scopeCut nmax k d = case (isLTE 1 d, isLTE d nmax) of
  (Yes posPrf, Yes scopePrf) => InDomain (MkCut k d {pos = posPrf} {inScope = scopePrf})
  _                          => OutOfDomain k d

public export
scopedCutTag : ScopedCut nmax -> String
scopedCutTag (InDomain _)    = "in_domain"
scopedCutTag (OutOfDomain _ _) = "out_of_domain_na"

||| 无理数 / 云线剩余（第八节）：分母不封顶，没有任何 k/N 能落这一刀。
||| 类型里故意没有 Nat 分母字段 —— 它不在任何一层 N 上，也不是 0。
public export
data UnboundedSeam : Type where
  SeamWithoutDenominator : (label : String) -> UnboundedSeam

||| 查它的分母：返回 Nothing（n/a 无分母），绝不返回 Just 0 冒充分母
public export
seamDenominator : UnboundedSeam -> Maybe Nat
seamDenominator (SeamWithoutDenominator _) = Nothing

-- ═══════════════════════ 6. 克莱因瓶：外定与内定不能同时定 ═══════════════════════

public export
data PinSide : Type where
  OuterFixed : (nmax : Nat) -> PinSide -- 外定 0~N → 内部 1/N, 1/N²… 细分（数值转移）
  InnerFixed : (d : Nat) -> PinSide    -- 内定某刀刻度 → 外部 N+1, 2N… 扩容（层级转移）

||| 翻面：翻一次，未定的另一侧换边，锚点挪一次
public export
pinFlip : PinSide -> PinSide
pinFlip (OuterFixed n) = InnerFixed n
pinFlip (InnerFixed d) = OuterFixed d

public export
pinFlipTwice : (p : PinSide) -> pinFlip (pinFlip p) = p
pinFlipTwice (OuterFixed n) = Refl
pinFlipTwice (InnerFixed d) = Refl

-- ═══════════════════════ 7. 四态循环（与 Haskell/Rust 同轴对账） ═══════════════════════

public export
data State = S1 | S2 | S3 | S4

public export
transition : State -> State
transition S1 = S2
transition S2 = S3
transition S3 = S4
transition S4 = S1

stateName : State -> String
stateName S1 = "S1"
stateName S2 = "S2"
stateName S3 = "S3"
stateName S4 = "S4"

||| 实测分类（运行时）：0=零标量（闭合/死标签） 1=非零标量 2=结构性空缺 ∅
public export
classify : DeltaE -> Int
classify (Scalar x) = if x == 0.0 then 0 else 1
classify VoidState  = 2

-- 顶层定理见证：类型检查通过即成立，不依赖 main 是否执行
public export
flipLevelOk : flipKind (flipKind LevelShift) = LevelShift
flipLevelOk = flipInvolutive LevelShift

public export
flipNumericOk : flipKind (flipKind NumericShift) = NumericShift
flipNumericOk = flipInvolutive NumericShift

public export
pinOuterOk : pinFlip (pinFlip (OuterFixed 9)) = OuterFixed 9
pinOuterOk = pinFlipTwice (OuterFixed 9)

-- ═══════════════════════ 自检入口（输出 key=value，供构建门禁与 Rust 对账） ═══════════════════════

main : IO ()
main = do
  -- 1. voidNotZero 已在类型层证明（IsZero VoidState -> Void）
  putStrLn "void_not_zero=PROVED"
  -- 2. 账本里放 [10, 20] 与 [VoidState, VoidState]：金额求和 = 30，空缺 2 笔单独记，不折 0 入账
  let (amt, vcnt) = bookWithVoid [10, 20] [VoidState, VoidState]
  putStrLn ("ledger_amount_sum=" ++ show amt)
  putStrLn ("ledger_void_count_separate=" ++ show vcnt)
  -- 3. 四象限 2×2 与第 5 象限不存在
  putStrLn ("quadrant_codes=" ++ show (quadrantCode (Det, NoStructure)) ++ show (quadrantCode (Det, HasStructure))
            ++ show (quadrantCode (NonDet, NoStructure)) ++ show (quadrantCode (NonDet, HasStructure)))
  putStrLn ("quadrant_4_exists=" ++ (case quadrantFromCode 4 of { Just _ => "yes"; Nothing => "no" }))
  -- 4. 四种转移与第 5 种不存在；3↔4 翻转对合
  putStrLn ("kind_codes=" ++ show (kindCode QuadrantShift) ++ show (kindCode SpacetimeShift)
            ++ show (kindCode LevelShift) ++ show (kindCode NumericShift))
  putStrLn ("kind_4_exists=" ++ (case kindFromCode 4 of { Just _ => "yes"; Nothing => "no" }))
  putStrLn ("flip_3_to=" ++ (case flipKind LevelShift of { NumericShift => "numeric"; _ => "other" }))
  putStrLn "flip_involutive=PROVED"
  -- 5. 分母域：N=9 时 1/9 在域内、1/11 蹲域外（n/a）、1/0 非法域外；层级扩张到 N=11 后 1/11 进域
  putStrLn ("cut_9_1_9=" ++ scopedCutTag (scopeCut 9 1 9))
  putStrLn ("cut_9_1_11=" ++ scopedCutTag (scopeCut 9 1 11))
  putStrLn ("cut_9_1_0=" ++ scopedCutTag (scopeCut 9 1 0))
  putStrLn ("cut_11_1_11=" ++ scopedCutTag (scopeCut 11 1 11))
  -- 6. 无理剩余无分母（n/a，不是 0）
  putStrLn ("seam_denominator=" ++ (case seamDenominator (SeamWithoutDenominator "irrational-seam") of
    Just _  => "some"
    Nothing => "na_none"))
  -- 7. 克莱因瓶翻面
  putStrLn ("pin_after_flip=" ++ (case pinFlip (OuterFixed 9) of
    InnerFixed 9 => "inner_fixed_9"
    _            => "other"))
  putStrLn "pin_flip_twice=PROVED"
  -- 8. 四态循环
  let s1 = transition S1
  let s2 = transition s1
  let s3 = transition s2
  let s4 = transition s3
  putStrLn ("state_cycle=" ++ stateName S1 ++ "->" ++ stateName s1 ++ "->" ++ stateName s2 ++ "->"
            ++ stateName s3 ++ "->" ++ stateName s4)
