import { ethers } from "ethers";

const ORACLE_ADDRESS = "0xc32e91671bBf96d1c1541A9DA32eF8C81f4C80b0"; 

const ORACLE_ABI = [
  "function getLatestPrice() external view returns (uint256)"
];

export async function fetchLivePrice(): Promise<string> {
  try {
    const provider = new ethers.JsonRpcProvider("https://ethereum-sepolia-rpc.publicnode.com");
    const contract = new ethers.Contract(ORACLE_ADDRESS, ORACLE_ABI, provider);
    const rawPrice = await contract.getLatestPrice();
    const formattedPrice = ethers.formatUnits(rawPrice, 18);
    return Number(formattedPrice).toLocaleString("en-US", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    });
  } catch (error) {
    console.error("Failed to fetch oracle price:", error);
    return "3,445.80"; // Fallback
  }
}