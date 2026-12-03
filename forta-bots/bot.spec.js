const { provideHandleTransaction, provideInitialize } = require("./bot");
const { ethers } = require("ethers");

describe("Yonodex Forta Bot", () => {
  let handleTransaction;
  let initialize;

  beforeAll(() => {
    initialize = provideInitialize();
    handleTransaction = provideHandleTransaction(initialize);
  });

  it("should detect a Settled event from an escrow contract", async () => {
    // Use ethers.utils.Interface for ethers v5
    const iface = new ethers.utils.Interface(["event Settled()"]);
    const mockSettledEvent = iface.encodeEventLog(
      iface.getEvent("Settled"),
      []
    );

    const mockTxEvent = {
      hash: "0x123",
      logs: [
        {
          address: "0x456",
          topics: mockSettledEvent.topics,
          data: mockSettledEvent.data,
        },
      ],
    };

    const findings = await handleTransaction(mockTxEvent);
    expect(findings.length).toBe(1);
    expect(findings[0].alertId).toBe("YONODEX-ESCROW-SETTLEMENT");
    expect(findings[0].metadata.escrowAddress).toBe("0x456");
  });

  it("should not detect anything on empty logs", async () => {
    const mockTxEvent = { hash: "0x789", logs: [] };
    const findings = await handleTransaction(mockTxEvent);
    expect(findings.length).toBe(0);
  });
});