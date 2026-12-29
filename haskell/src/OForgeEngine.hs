{-# LANGUAGE ForeignFunctionInterface #-}
module OForgeEngine where

-- O-Forge · Haskell 炼金锤（The Alchemist）
-- 复用 OModel.hs 的全部纯函数核（同一 Haskell 进程/DLL 内直接 import 调用，不开第二个 DLL、不起第二个 RTS）。
-- 输入输出全部离散整数：CLongLong（i64）数组传递，绝不使用浮点 Double。
-- FFI 纪律：返回 CInt 1 仅表示函数执行完成；业务状态写 out[0]（0=∅, 1=Real, 2=Deferred, 3=⊥）；
--           out[1]（数值槽）仅在状态为 Real(1) 时写入，其余状态保持调用方哨兵不动。

import Data.Int (Int64)
import Foreign.C.Types (CInt(..), CLLong(..))
import Foreign.Ptr (Ptr)
import Foreign.Storable (poke)
import Foreign.Marshal.Array (peekArray, pokeArray, advancePtr)

import OModel
  ( DEdge(..)
  , deriveDiffPure, drStatus, drVal, drAux
  , reconcilePure
  , applyRulesPure
  , structLossPure
  , meetPure
  )

sReal, sEmpty, sDeferred, sFail :: Int
sReal = 1
sEmpty = 0
sDeferred = 2
sFail = 3

-- 差值推演：edgePacked 为 [u0,v0,w0, u1,v1,w1, ...] 长度 3*m
-- out[0]=status, out[1]=value(仅 Real 写), out[2]=aux(visited / qt / witness 边号)
foreign export ccall om_fe_derive ::
  CInt -> CInt -> Ptr CLLong -> CInt -> CInt -> Ptr CLLong -> IO CInt
om_fe_derive n m packed qs qt out
  | n < 1 || m < 0 || qs < 0 || qt < 0 || qs >= n || qt >= n = do
      poke (out `plusPtrI` 2) (-2)
      return 0
  | otherwise = do
      raw <- peekArray (fromIntegral m * 3) packed
      let ints = map fromIntegral raw :: [Int]
          es = toEdges ints
          r = deriveDiffPure (fromIntegral n) (fromIntegral m) es (fromIntegral qs) (fromIntegral qt)
      if drAux r == -2 && drStatus r == sFail
        then do
          poke (out `plusPtrI` 2) (-2)
          return 0
        else do
          poke out (fromIntegral (drStatus r))
          poke (out `plusPtrI` 2) (fromIntegral (drAux r))
          case drVal r of
            Just v  -> poke (out `plusPtrI` 1) (fromIntegral v)
            Nothing -> return ()
          return 1
  where
    toEdges (u:v:w:rest) = DEdge u v (toInteger w) : toEdges rest
    toEdges _ = []

-- 双账对账：out[0]=status, out[1]=value(仅 Real 写), out[2]=why(1双证/2冲突/3孤证/4某册⊥)
foreign export ccall om_fe_reconcile ::
  CInt -> CLLong -> CInt -> CLLong -> Ptr CLLong -> IO CInt
om_fe_reconcile sa va sb vb out = do
  let (st, mv, why) = reconcilePure (fromIntegral sa) (toInteger va) (fromIntegral sb) (toInteger vb)
  if why == -2
    then do
      poke (out `plusPtrI` 2) (-2)
      return 0
    else do
      poke out (fromIntegral st)
      poke (out `plusPtrI` 2) (fromIntegral why)
      case mv of
        Just v  -> poke (out `plusPtrI` 1) (fromIntegral v)
        Nothing -> return ()
      return 1

-- 结构对齐误差：packed 为 [st0,val0,tar0, ...] 长度 3*n
-- out[0]=aligned, out[1]=void, out[2]=defer, out[3]=fail, out[4]=totalStatus, out[5]=totalErr(仅 Real 写), out[6]=firstOpen
foreign export ccall om_fe_loss ::
  CInt -> Ptr CLLong -> Ptr CLLong -> IO CInt
om_fe_loss n packed out
  | n < 0 = return 0
  | otherwise = do
      raw <- peekArray (fromIntegral n * 3) packed
      let rows = triplesZ raw
          sts = [s | (s, _, _) <- rows]
          vals = [v | (_, v, _) <- rows]
          tars = [t | (_, _, t) <- rows]
          (al, vo, df, fa, ts, mtot, firstOpen) = structLossPure sts vals tars
      if al < 0
        then do
          poke (plusPtrI out 6) (-2)
          return 0
        else do
          poke out (fromIntegral al)
          poke (plusPtrI out 1) (fromIntegral vo)
          poke (plusPtrI out 2) (fromIntegral df)
          poke (plusPtrI out 3) (fromIntegral fa)
          poke (plusPtrI out 4) (fromIntegral ts)
          poke (plusPtrI out 6) (fromIntegral firstOpen)
          case mtot of
            Just v  -> poke (plusPtrI out 5) (fromIntegral v)
            Nothing -> return ()
          return 1
  where
    triplesZ (a:b:c:rest) = (fromIntegral a, toInteger b, toInteger c) : triplesZ rest
    triplesZ _ = []

-- Z4 单轮闭包：esPacked=[s,r,d,...]（CInt 数组）、rulesPacked=[r1,r2,rOut,...]（CInt 数组）
-- 输出 outS/outR/outD（新三元组）与 outW1/outW2（母边下标对）均为 CInt 数组；
-- out[0]=status, out[1]=nNew(仅 Real 写), out[2]=aux(cap 或所需槽数)
foreign export ccall om_fe_z4 ::
  CInt -> Ptr CInt -> CInt -> Ptr CInt -> CInt ->
  Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt -> Ptr CInt ->
  Ptr CLLong -> IO CInt
om_fe_z4 m esP p rP cap outS outR outD outW1 outW2 out
  | m < 0 || p < 0 || cap < 0 = do
      poke (plusPtrI out 2) (-2)
      return 0
  | otherwise = do
      esRaw <- map fromIntegral <$> peekArray (fromIntegral m * 3) esP :: IO [Int]
      rRaw <- map fromIntegral <$> peekArray (fromIntegral p * 3) rP :: IO [Int]
      let es = triples esRaw
          rules = triples rRaw
          (news, wits) = applyRulesPure es rules
          nNew = length news
          capI = fromIntegral cap
      if nNew > capI
        then do
          poke out (fromIntegral sDeferred)
          poke (plusPtrI out 2) (fromIntegral nNew)
          return 1
        else do
          pokeArray outS (map (\(a,_,_) -> fromIntegral a) news :: [CInt])
          pokeArray outR (map (\(_,b,_) -> fromIntegral b) news :: [CInt])
          pokeArray outD (map (\(_,_,c) -> fromIntegral c) news :: [CInt])
          pokeArray outW1 (map (\(w1,_) -> fromIntegral w1) wits :: [CInt])
          pokeArray outW2 (map (\(_,w2) -> fromIntegral w2) wits :: [CInt])
          poke out (fromIntegral sReal)
          poke (plusPtrI out 1) (fromIntegral nNew)
          poke (plusPtrI out 2) (fromIntegral capI)
          return 1
  where
    triples (a:b:c:rest) = (a,b,c) : triples rest
    triples _ = []

-- meet 格律：out[0]=status
foreign export ccall om_fe_meet :: CInt -> CInt -> Ptr CLLong -> IO CInt
om_fe_meet a b out = do
  case meetPure (fromIntegral a) (fromIntegral b) of
    Nothing -> do
      poke out (-2)
      return 0
    Just s -> do
      poke out (fromIntegral s)
      return 1

-- out 统一为 Ptr CLLong，按 8 字节元素步进
plusPtrI :: Ptr CLLong -> Int -> Ptr CLLong
plusPtrI p i = advancePtr p i
