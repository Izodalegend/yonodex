# Yonodex Smart Contract Audit Readiness

*Status: Pre-Audit Preparation (Phase 5.D)*

## 1. Scope of Audit
The external audit will focus on the Solidity smart contracts located in `contracts-foundry/src/`. 
- `YonodexEscrow.sol`
- `YonodexEscrowFactory.sol`
- `YonodexHTLC.sol`
- `YonodexRouter.sol`
- `YonodexPaymaster.sol`
- `YonodexOracle.sol`
- `YonodexToken.sol`
- `YonodexVotingEscrow.sol`
- `YonodexGuardian.sol`

## 2. Architecture Summary
Yonodex is a P2P DEX. The smart contracts handle:
- **Settlement:** Isolated 2-of-2 multisig escrows per trade (with EIP-712 signatures).
- **Cross-Chain:** HTLCs for atomic swaps.
- **Governance:** TEFA (ERC-20) and veTEFA (voting escrow).
- **Routing:** Multi-hop and split routing via a stateless router.
- **Oracles:** Dual-oracle price feeds (Chainlink + Pyth) with divergence checks.

## 3. Known Issues & Accepted Risks
The following findings from static analysis (Slither) have been reviewed and accepted:

1.  **`reentrancy-balance` in `YonodexEscrow._pullExact`**: 
    *   *Reason for acceptance:* This is a false positive. We intentionally read balances before and after the transfer to reject fee-on-transfer tokens. The function is called inside a `nonReentrant` context.
2.  **`incorrect-equality` in `YonodexEscrow._pullExact`**:
    *   *Reason for acceptance:* We strictly enforce exact-amount transfers. A fee-on-transfer token should revert the transaction.
3.  **`unused-return` in `YonodexOracle.getLatestPrice`**:
    *   *Reason for acceptance:* The `startedAt` variable from Chainlink is intentionally ignored as it is not relevant to our staleness check.

## 4. Test Coverage
Current test coverage (Foundry):
- **Line Coverage:** 84.64%
- **Branch Coverage:** 61.26%

**Action Items Before Audit:**
- Increase branch coverage in `YonodexVotingEscrow` (currently 20%) by testing all linear decay branches.
- Increase branch coverage in `YonodexOracle` (currently 42%) by testing the zero-shift Pyth exponent and stale Chainlink round.
- Add tests for `YonodexPaymaster` to cover the `_validatePaymasterUserOp` return value.

## 5. Security Invariants
1. No funds can leave an Escrow without two valid EIP-712 signatures or the expiration of the timelock.
2. `YonodexToken` cannot mint more than the 100,000,000 hard cap.
3. `YonodexGuardian.pauseEscrowCreation()` only affects the Factory; it cannot freeze existing escrows.

---
*Last Updated: December 2026*