#include <HsFFI.h>
#if defined(__cplusplus)
extern "C" {
#endif
extern HsDouble conserveEnergyC(HsPtr a1, HsInt32 a2);
extern HsInt32 transitionC(HsInt32 a1);
extern HsInt32 hs_quadrant_of(HsInt32 a1, HsInt32 a2);
extern HsInt32 hs_transfer_kind_valid(HsInt32 a1);
extern HsInt32 hs_post_transfer(HsInt32 a1, HsInt32 a2, HsInt32 a3, HsInt64 a4, HsInt32 a5, HsPtr a6, HsPtr a7, HsPtr a8, HsPtr a9);
extern HsInt64 hs_sum_balances(HsPtr a1);
extern HsInt32 hs_q1_verify_steps(HsInt32 a1);
extern HsInt32 hs_q1_shortfall(HsInt32 a1, HsInt32 a2);
extern HsInt64 hs_q1_candidates(HsInt32 a1);
extern HsInt64 hs_batch_prune(HsInt64 a1, HsInt64 a2);
extern HsInt64 hs_verify_cost(HsInt64 a1, HsInt64 a2);
extern HsInt64 hs_engineering_cost(HsInt32 a1, HsInt64 a2);
#if defined(__cplusplus)
}
#endif

