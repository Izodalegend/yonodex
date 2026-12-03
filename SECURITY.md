# Yonodex Security Operations

*Whitepaper Layer 9: Active Defense & Real-Time Monitoring*

This document outlines the operational security procedures for the Yonodex protocol. 

## 1. Forta Network (Anomaly Detection)
We have deployed a custom Forta Bot (`forta-bots/bot.js`) that monitors the Sepolia testnet for:
- Large escrow settlements (> 100 ETH)
- Escrow refund events
- Oracle price divergence (> 1%)

**Alert Routing:**
- **Severity Medium:** Sent to the Discord #security-alerts channel.
- **Severity High:** Triggers PagerDuty on-call rotation.
- **Severity Critical:** Automatically executes the Emergency Guardian script (see below).

## 2. OpenZeppelin Defender (Automated Response)
The `YonodexGuardian` contract has a `pauseEscrowCreation()` function that can be called by the 4-of-7 multisig. To automate this response:

1. Log in to [OpenZeppelin Defender](https://defender.openzeppelin.com/).
2. Create an **Autotask** (JavaScript script) that listens for Forta webhooks.
3. Configure the Autotask to call `YonodexGuardian.pauseEscrowCreation()` if a `YONODEX-ESCROW-SETTLEMENT` alert with severity `Critical` is received.
4. Fund the Defender Relayer with 0.1 Sepolia ETH.

## 3. Tenderly (Pre-Flight Simulation)
Before executing a trade, the Yonodex frontend will simulate the transaction on Tenderly to predict gas usage and detect reverts.

**Configuration:**
- **Tenderly Project:** `yonodex`
- **Forked Network:** Sepolia
- **API Endpoint:** `https://api.tenderly.co/api/v1/account/yonodex/project/yonodex/simulate`

## 4. Immunefi Bug Bounty Program
We will launch a $1,000,000 bug bounty on [Immunefi](https://immunefi.com/) prior to mainnet launch.

**Scope:**
- `YonodexEscrow.sol`
- `YonodexEscrowFactory.sol`
- `YonodexHTLC.sol`
- `YonodexRouter.sol`
- `YonodexPaymaster.sol`

**Bounty Tiers:**
- **Critical (up to $1,000,000):** Direct theft of user funds.
- **High (up to $250,000):** Temporary freezing of funds.
- **Medium (up to $50,000):** Oracle manipulation.
- **Low (up to $5,000):** Best practices.

**White-Hat Coordination:**
- Email: `security@yonodex.org` (PGP encrypted).
- 24-hour response SLA.

---
*Last Updated: December 2026*