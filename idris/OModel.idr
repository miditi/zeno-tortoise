module OModel

import public Data.Nat

%default total

||| 域声明：
||| 1. 编号采用体系内 0 基坐标（0,1,2,3…），跨体系引用须先声明此域；0 号位固定为 S0 / ∅ 起点位。
||| 2. Tri 字母表取 O-WIKI [[term-tri]]：机器只认 -1 : 0 : 1 : ∅（2^2 = 4 格）。
|||    TVoid（∅）与 TZero（数值 0）是两个不同构造子，TVoid 无数值字段。
||| 3. OStatus 是 O17「R ∪ {∅, ⊥}」的 2^2 补位扩展：坐标 0=Empty(∅, S0 位)，1=RealS(已定值)，
|||    2=Deferred(保留位/膜接口未回锚，占位不给终值)，3=FailS(⊥ 冲突，吸收一切)。
||| 4. 前缀减法 ⊖ 的长度守恒在类型层证明：切下的 + 剩下的 = 原长，刀不会凭空吞字节。

public export
data Tri : Type where
  TVoid : Tri   -- ∅：未编码进字母表的语义 / 未标定（S0 坐标 0）
  TZero : Tri   -- 数值 0（坐标 1）
  TPos  : Tri   -- +1（坐标 2）
  TNeg  : Tri   -- -1（坐标 3）

public export
triCoord : Tri -> Nat
triCoord TVoid = 0
triCoord TZero = 1
triCoord TPos  = 2
triCoord TNeg  = 3

public export
triFromCoord : Nat -> Maybe Tri
triFromCoord 0 = Just TVoid
triFromCoord 1 = Just TZero
triFromCoord 2 = Just TPos
triFromCoord 3 = Just TNeg
triFromCoord _ = Nothing

||| 数值读取：只有非 ∅ 的 Tri 才给出 Just 整数；∅ 给 Nothing，绝不给 Just 0
public export
triVal : Tri -> Maybe Int
triVal TVoid = Nothing
triVal TZero = Just 0
triVal TPos  = Just 1
triVal TNeg  = Just (the Int (-1))

public export
voidNotZeroTri : TVoid = TZero -> Void
voidNotZeroTri Refl impossible

public export
triVoidIsS0 : triCoord TVoid = 0
triVoidIsS0 = Refl

public export
triCode4Absent : triFromCoord 4 = Nothing
triCode4Absent = Refl

public export
voidValIsNothing : triVal TVoid = Nothing
voidValIsNothing = Refl

public export
zeroValIsJustZero : triVal TZero = Just 0
zeroValIsJustZero = Refl

||| 外部语义标签进机器的映射门（term-tri：未编码进字母表的标签机器读到就是 ∅，不是 0）
public export
mapTag : String -> Tri
mapTag "neg"           = TNeg
mapTag "zero"          = TZero
mapTag "pos"           = TPos
mapTag "stance=patrol" = TVoid
mapTag _               = TVoid

public export
stanceTagIsVoid : mapTag "stance=patrol" = TVoid
stanceTagIsVoid = Refl

public export
stanceTagValNotZero : triVal (mapTag "stance=patrol") = Nothing
stanceTagValNotZero = Refl

-- ───────────────────────── OStatus：2×2 = 4 格状态半格 ─────────────────────────

public export
data OStatus : Type where
  Empty    : OStatus  -- 坐标 0（S0 位）：∅ 未标定 / 推不出
  RealS    : OStatus  -- 坐标 1：已定且可取值
  Deferred : OStatus  -- 坐标 2：保留位（膜接口槽已申请外部通道，未回锚前不给终值）
  FailS    : OStatus  -- 坐标 3：⊥ 冲突 / 自相矛盾（吸收一切）

public export
statusCoord : OStatus -> Nat
statusCoord Empty    = 0
statusCoord RealS    = 1
statusCoord Deferred = 2
statusCoord FailS    = 3

public export
statusFromCoord : Nat -> Maybe OStatus
statusFromCoord 0 = Just Empty
statusFromCoord 1 = Just RealS
statusFromCoord 2 = Just Deferred
statusFromCoord 3 = Just FailS
statusFromCoord _ = Nothing

||| 格律 join（16 分支无重叠显式枚举）：
|||   Fail(⊥) 优先吸收一切（含 Fail 与 Empty 相遇得 Fail，继承 O17「失败不掩盖未定」）；
|||   其次 Empty(∅) 优先于数值与保留位（有未标定缝就不给终值）；
|||   再其次 Deferred（保留位未接入时不能给 Real 终值，只给 Deferred）；
|||   只有两方都是 RealS 才是 RealS。
public export
meet : OStatus -> OStatus -> OStatus
meet Empty    Empty    = Empty
meet Empty    RealS    = Empty
meet Empty    Deferred = Empty
meet Empty    FailS    = FailS
meet RealS    Empty    = Empty
meet RealS    RealS    = RealS
meet RealS    Deferred = Deferred
meet RealS    FailS    = FailS
meet Deferred Empty    = Empty
meet Deferred RealS    = Deferred
meet Deferred Deferred = Deferred
meet Deferred FailS    = FailS
meet FailS    Empty    = FailS
meet FailS    RealS    = FailS
meet FailS    Deferred = FailS
meet FailS    FailS    = FailS

public export
meetFailAbsorbs : (s : OStatus) -> meet FailS s = FailS
meetFailAbsorbs Empty    = Refl
meetFailAbsorbs RealS    = Refl
meetFailAbsorbs Deferred = Refl
meetFailAbsorbs FailS    = Refl

public export
meetEmptyNotReal : meet Empty RealS = Empty
meetEmptyNotReal = Refl

public export
meetDeferredNotReal : meet Deferred RealS = Deferred
meetDeferredNotReal = Refl

public export
meetIdem : (s : OStatus) -> meet s s = s
meetIdem Empty    = Refl
meetIdem RealS    = Refl
meetIdem Deferred = Refl
meetIdem FailS    = Refl

public export
meetComm : (a, b : OStatus) -> meet a b = meet b a
meetComm Empty    Empty    = Refl
meetComm Empty    RealS    = Refl
meetComm Empty    Deferred = Refl
meetComm Empty    FailS    = Refl
meetComm RealS    Empty    = Refl
meetComm RealS    RealS    = Refl
meetComm RealS    Deferred = Refl
meetComm RealS    FailS    = Refl
meetComm Deferred Empty    = Refl
meetComm Deferred RealS    = Refl
meetComm Deferred Deferred = Refl
meetComm Deferred FailS    = Refl
meetComm FailS    Empty    = Refl
meetComm FailS    RealS    = Refl
meetComm FailS    Deferred = Refl
meetComm FailS    FailS    = Refl

-- ───────────────────────── 前缀减法 ⊖（结构递归 + 长度守恒证明） ─────────────────────────

public export
subTake : Nat -> List a -> List a
subTake Z _         = []
subTake (S k) []        = []
subTake (S k) (x :: xs) = x :: subTake k xs

public export
subDrop : Nat -> List a -> List a
subDrop Z xs         = xs
subDrop (S k) []        = []
subDrop (S k) (x :: xs) = subDrop k xs

||| 前缀减法长度守恒：消耗单元与剩余单元合起来严格等于原长，∅ 不靠偷字节填平
public export
prefixSubLen : (n : Nat) -> (xs : List a) -> length (subTake n xs) + length (subDrop n xs) = length xs
prefixSubLen Z xs = Refl
prefixSubLen (S k) [] = Refl
prefixSubLen (S k) (x :: xs) = cong S (prefixSubLen k xs)

||| N1 质数定义域：n < 3 为域外（0、1、2 均拒），与标准数论 2 为质数不同
public export
isN1Domain : Nat -> Bool
isN1Domain Z               = False
isN1Domain (S Z)           = False
isN1Domain (S (S Z))       = False
isN1Domain (S (S (S k)))   = True

public export
n1DomainZeroOut : isN1Domain 0 = False
n1DomainZeroOut = Refl

public export
n1DomainTwoOut : isN1Domain 2 = False
n1DomainTwoOut = Refl

public export
n1DomainThreeIn : isN1Domain 3 = True
n1DomainThreeIn = Refl

-- ───────────────────────── 四种转移与翻转对合（0 基坐标） ─────────────────────────

public export
data TransferKind : Type where
  QuadrantShift  : TransferKind  -- 坐标 0：象限转移
  SpacetimeShift : TransferKind  -- 坐标 1：时空转移（旁证横挪，非回放）
  LevelShift     : TransferKind  -- 坐标 2：层级/坐标系扩张转移（1 基口径的「3」）
  NumericShift   : TransferKind  -- 坐标 3：数值转移（细单位重标定；1 基口径的「4」）

public export
kindCoord : TransferKind -> Nat
kindCoord QuadrantShift  = 0
kindCoord SpacetimeShift = 1
kindCoord LevelShift     = 2
kindCoord NumericShift   = 3

public export
kindFromCoord : Nat -> Maybe TransferKind
kindFromCoord 0 = Just QuadrantShift
kindFromCoord 1 = Just SpacetimeShift
kindFromCoord 2 = Just LevelShift
kindFromCoord 3 = Just NumericShift
kindFromCoord _ = Nothing

public export
flipT : TransferKind -> TransferKind
flipT QuadrantShift  = QuadrantShift
flipT SpacetimeShift = SpacetimeShift
flipT LevelShift     = NumericShift
flipT NumericShift   = LevelShift

public export
flipTInvolutive : (k : TransferKind) -> flipT (flipT k) = k
flipTInvolutive QuadrantShift  = Refl
flipTInvolutive SpacetimeShift = Refl
flipTInvolutive LevelShift     = Refl
flipTInvolutive NumericShift   = Refl

public export
kind4Absent : kindFromCoord 4 = Nothing
kind4Absent = Refl

-- ───────────────────────── 四相台账（绿/黄/红/黑，黑=未到的路占位） ─────────────────────────

public export
data Phase : Type where
  Green  : Phase  -- 已证（外部裁判复跑通过）
  Yellow : Phase  -- 待核 / 孤证未对账
  Red    : Phase  -- 判负（已跑失败）
  Black  : Phase  -- 未到的路（占位，不冒充已测）

public export
phaseCoord : Phase -> Nat
phaseCoord Green  = 0
phaseCoord Yellow = 1
phaseCoord Red    = 2
phaseCoord Black  = 3

public export
phaseFromCoord : Nat -> Maybe Phase
phaseFromCoord 0 = Just Green
phaseFromCoord 1 = Just Yellow
phaseFromCoord 2 = Just Red
phaseFromCoord 3 = Just Black
phaseFromCoord _ = Nothing

-- ───────────────────────── 分母域 Cut（复用已验证的 LTE auto 证明结构） ─────────────────────────

public export
data Cut : (nmax : Nat) -> Type where
  MkCut : (k : Nat) -> (d : Nat) -> {auto pos : LTE 1 d} -> {auto inScope : LTE d nmax} -> Cut nmax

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
scopedCutTag (InDomain _)       = "in_domain"
scopedCutTag (OutOfDomain _ _)  = "out_of_domain_na"

||| 四引擎同构定义编号（体系内指针映射，不冒充 O17 段号）：
||| 0 号引擎 = 减法切割引擎（前缀减法 ⊖ + 指针 token）
||| 1 号引擎 = 关系套用引擎（关系符号复合闭包 + 势能推演）
||| 2 号引擎 = 对账审计引擎（双账不共模 + meet 格律 + 留一指认）
||| 3 号引擎 = 结构对齐引擎（结构对齐误差替代概率 loss + 四转移守恒记账）
public export
engineName : Nat -> Maybe String
engineName 0 = Just "prefix_subtraction"
engineName 1 = Just "relation_compose"
engineName 2 = Just "dual_reconcile"
engineName 3 = Just "structural_align"
engineName _ = Nothing

main : IO ()
main = do
  putStrLn "domain_and_s0=base0_s0_void_at_coord0"
  putStrLn ("tri_codes=" ++ (case triFromCoord 4 of
    Nothing => "0123_no4"
    Just _  => "BAD"))
  putStrLn ("void_vs_zero=" ++ (case (triVal TVoid, triVal TZero) of
    (Nothing, Just 0) => "TVoid_Nothing_TZero_Just0"
    _                 => "BAD"))
  putStrLn ("stance_tag_void=" ++ (case triVal (mapTag "stance=patrol") of
    Nothing => "PROVED_not_zero"
    Just _  => "BAD"))
  putStrLn ("status_codes=" ++ (case statusFromCoord 4 of
    Nothing => "0123_no4"
    Just _  => "BAD"))
  putStrLn ("meet_fail_absorbs=" ++ (case meet FailS Deferred of
    FailS => "PROVED"
    _     => "BAD"))
  putStrLn ("meet_empty_real=" ++ (case meet Empty RealS of
    Empty => "PROVED"
    _     => "BAD"))
  putStrLn ("meet_deferred_real=" ++ (case meet Deferred RealS of
    Deferred => "PROVED"
    _        => "BAD"))
  putStrLn ("prefix_sub_len_sample=" ++ (case length (subTake 2 (the (List Nat) [10, 20, 30])) + length (subDrop 2 (the (List Nat) [10, 20, 30])) of
    3 => "2_plus_1_eq_3"
    _ => "BAD"))
  putStrLn ("n1_prime_domain=" ++ (case (isN1Domain 0, isN1Domain 2, isN1Domain 3) of
    (False, False, True) => "0_1_2_out_3_in"
    _                    => "BAD"))
  putStrLn ("transfer_codes=" ++ (case kindFromCoord 4 of
    Nothing => "0123_no4"
    Just _  => "BAD"))
  putStrLn ("flip_level_numeric=" ++ (case flipT LevelShift of
    NumericShift => "to_numeric"
    _            => "BAD"))
  putStrLn ("phase_codes=" ++ (case phaseFromCoord 4 of
    Nothing => "0123_black_unreached"
    Just _  => "BAD"))
  putStrLn ("engine_slots=" ++ (case (engineName 0, engineName 3, engineName 4) of
    (Just _, Just _, Nothing) => "4_engines_0_to_3_no4"
    _                         => "BAD"))
  putStrLn ("cut_9_1_9=" ++ scopedCutTag (scopeCut 9 1 9))
  putStrLn ("cut_9_1_11=" ++ scopedCutTag (scopeCut 9 1 11))
