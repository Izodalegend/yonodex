import { ethers } from "ethers";

// ============================================================================
// Yonodex Oracle — dual-source price feed
//
//   1. DISPLAY price   → Coinbase public API (real-time, feeds the chart)
//   2. SETTLEMENT price → YonodexOracle aggregator on Sepolia
//                         (Chainlink + Pyth, 1h staleness + 1% divergence)
//
// The chart and the big number render the DISPLAY price so the UI is always
// alive. The aggregator's answer (freshness included) is shown alongside so
// nobody mistakes the display feed for settlement authority.
// ============================================================================

const ORACLE_ADDRESS = "0xc32e91671bBf96d1c1541A9DA32eF8C81f4C80b0";
const ORACLE_ABI = [
  "function getLatestPrice() external view returns (uint256)",
];

const CHAINLINK_SEPOLIA_ETH_USD = "0x694AA1769357215DE4FAC081bf1f309aDC325306";
const CHAINLINK_ABI = [
  "function latestRoundData() external view returns (uint80,int256,uint256,uint256,uint80)",
];

const SEPOLIA_RPC = "https://ethereum-sepolia-rpc.publicnode.com";
const COINBASE_SPOT = "https://api.coinbase.com/v2/prices/ETH-USD/spot";

const DIRECT_STALENESS_SECONDS = 24 * 60 * 60;

export type PriceSnapshot = {
  /** Live display price (Coinbase spot). Feeds chart + big number. */
  display: string;
  /** On-chain settlement price from YonodexOracle aggregator (may be stale on Sepolia). */
  settlement: string;
  /** Seconds since the settlement feed was last updated, if known. */
  settlementAgeSeconds: number | null;
  /** Where the display price came from (for transparency). */
  displaySource: "coinbase" | "chainlink-direct" | "fallback";
};

function fmt(value: number): string {
  return value.toLocaleString("en-US", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
}

async function fetchCoinbaseSpot(): Promise<number | null> {
  try {
    const res = await fetch(COINBASE_SPOT);
    if (!res.ok) return null;
    const json = await res.json();
    const amount = Number(json?.data?.amount);
    return isFinite(amount) && amount > 0 ? amount : null;
  } catch (err) {
    console.warn("Coinbase spot fetch failed:", err);
    return null;
  }
}

async function fetchChainlinkDirect(
  provider: ethers.JsonRpcProvider
): Promise<{ price: number; ageSeconds: number } | null> {
  try {
    const chainlink = new ethers.Contract(CHAINLINK_SEPOLIA_ETH_USD, CHAINLINK_ABI, provider);
    const [, answer, , updatedAt] = await chainlink.latestRoundData();
    const now = Math.floor(Date.now() / 1000);
    const age = now - Number(updatedAt);
    if (age > DIRECT_STALENESS_SECONDS) return null;
    const price = Number(ethers.formatUnits(answer, 8));
    return isFinite(price) && price > 0 ? { price, ageSeconds: age } : null;
  } catch (err) {
    console.warn("Chainlink direct fetch failed:", err);
    return null;
  }
}

async function fetchAggregator(
  provider: ethers.JsonRpcProvider
): Promise<number | null> {
  try {
    const contract = new ethers.Contract(ORACLE_ADDRESS, ORACLE_ABI, provider);
    const raw = await contract.getLatestPrice();
    const price = Number(ethers.formatUnits(raw, 18));
    return isFinite(price) && price > 0 ? price : null;
  } catch {
    // Expected on Sepolia — Pyth feed is stale → StalePrice() revert
    return null;
  }
}

export async function fetchLivePrice(): Promise<PriceSnapshot> {
  const provider = new ethers.JsonRpcProvider(SEPOLIA_RPC);

  // ---- Display source: Coinbase (real-time) ----
  let displayValue: number | null = await fetchCoinbaseSpot();
  let displaySource: PriceSnapshot["displaySource"] = displayValue ? "coinbase" : "fallback";

  // ---- Settlement source: on-chain ----
  let settlementValue: number | null = await fetchAggregator(provider);
  let settlementAge: number | null = null;

  if (settlementValue === null) {
    // Aggregator reverted (StalePrice on Sepolia). Read Chainlink directly
    // so the "settlement" number is at least truthful about the on-chain state.
    const direct = await fetchChainlinkDirect(provider);
    if (direct) {
      settlementValue = direct.price;
      settlementAge = direct.ageSeconds;
    }
  }

  // If Coinbase failed, fall back to the settlement value for the display
  if (displayValue === null && settlementValue !== null) {
    displayValue = settlementValue;
    displaySource = "chainlink-direct";
  }

  // Last resort
  if (displayValue === null) {
    displayValue = 3445.80;
    displaySource = "fallback";
  }

  const settlementDisplay =
    settlementValue !== null ? fmt(settlementValue) : "n/a";

  return {
    display: fmt(displayValue),
    settlement: settlementDisplay,
    settlementAgeSeconds: settlementAge,
    displaySource,
  };
}