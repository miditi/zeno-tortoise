-- 本文件由 build.rs 根据 model.o 自动生成，人不要手改它；改 model.o 后重新 cargo build 即可
module OForgeContract

import public OModel

%default total

pubBudget : Nat
pubBudget = 64

pubVocabSlots : Nat
pubVocabSlots = 16

specCut : Cut 9
specCut = MkCut 1 9

specMapTagProof : mapTag "stance=patrol" = TVoid
specMapTagProof = Refl

specMapTagValEq : triVal (mapTag "stance=patrol") = triVal TVoid
specMapTagValEq = Refl

main : IO ()
main = do
  putStrLn (case specCut of
    MkCut k d => "contract_cut=proved_" ++ show k ++ "_" ++ show d ++ "_nmax_9")
  putStrLn (case specMapTagProof of
    Refl => "maptag_proof=PROVED")
  putStrLn (case isLTE 1 pubBudget of
    Yes _ => "budget_min1=PROVED"
    No _  => "budget_min1=FAIL")
  putStrLn (case isLTE 4 pubVocabSlots of
    Yes _ => "vocab_min4=PROVED"
    No _  => "vocab_min4=FAIL")
