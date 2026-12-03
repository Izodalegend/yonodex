const { ethers } = require("ethers");
const { Finding, FindingSeverity, FindingType, getEthersProvider } = require("forta-agent");

// Address of our deployed contracts on Sepolia
const ESCROW_FACTORY = "0x9ec7E4166847F13baeD8e1A2503f5644F0b4F3DB";
const ORACLE_CONTRACT = "0xc32e91671bBf96d1c1541A9DA32eF8C81f4C80b0";

// Event signatures
const ESCROW_CREATED = "event EscrowCreated(address indexed escrow, address indexed buyer, address indexed seller, bytes32 salt)";
const SETTLED = "event Settled()";
const REFUNDED = "event Refunded(address indexed party, uint256 amount, uint256 timestamp)";

let factoryInterface;
let provider;

function provideInitialize() {
  return async function initialize() {
    provider = getEthersProvider();
    // Use ethers.utils.Interface for ethers v5
    factoryInterface = new ethers.utils.Interface([ESCROW_CREATED, SETTLED, REFUNDED]);
  };
}

function provideHandleTransaction(initialize) {
  return async function handleTransaction(txEvent) {
    const findings = [];
    await initialize();

    const logs = txEvent.logs;
    for (const log of logs) {
      try {
        const parsedLog = factoryInterface.parseLog(log);
        
        if (parsedLog && (parsedLog.name === "Settled" || parsedLog.name === "Refunded")) {
          findings.push(
            Finding.fromObject({
              name: "Escrow Settlement Detected",
              description: `An escrow contract was settled or refunded.`,
              alertId: "YONODEX-ESCROW-SETTLEMENT",
              severity: FindingSeverity.Medium,
              type: FindingType.Info,
              metadata: {
                escrowAddress: log.address,
                transactionHash: txEvent.hash,
              },
            })
          );
        }
      } catch (e) {
        // Ignore logs that don't match our interface
      }
    }

    return findings;
  };
}

module.exports = {
  initialize: provideInitialize(),
  handleTransaction: provideHandleTransaction(provideInitialize()),
  provideInitialize,
  provideHandleTransaction,
};