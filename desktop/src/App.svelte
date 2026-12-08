<script lang="ts">
  import { onMount } from "svelte";
  import { invoke } from "@tauri-apps/api/core";
  import WalletConnect from "./lib/WalletConnect.svelte";
  import Portfolio from "./lib/Portfolio.svelte";
  import TradeHistory from "./lib/TradeHistory.svelte";
  import TorStatus from "./lib/TorStatus.svelte";
  import Unlock from "./lib/Unlock.svelte";
  import { dbIsUnlocked } from "./db";
  import type { EIP1193Provider } from "./wallet";
  import { fetchLivePrice } from "./oracle";

  const version = "0.1.5";
  const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

  let unlocked = $state(false);
  let checkingUnlock = $state(true);
  let wallet = $state<{ address: string; provider: EIP1193Provider } | null>(null);
  
  let ipfsCid = $state<string | null>(null);
  let isUploading = $state(false);

  let oraclePrice = $state("3,445.80");
  let isFetchingPrice = $state(false);

  // Mock Data for Order Book
  let asks = $state([
    { price: "3,450.20", amount: "1.240", total: "4,278.2" },
    { price: "3,448.10", amount: "2.500", total: "8,620.2" },
    { price: "3,447.80", amount: "0.850", total: "2,930.6" },
  ]);
  let bids = $state([
    { price: "3,445.50", amount: "0.850", total: "2,928.6" },
    { price: "3,442.00", amount: "3.120", total: "10,739.0" },
    { price: "3,441.50", amount: "1.500", total: "5,162.2" },
  ]);

  onMount(async () => {
    if (!isTauri) {
      checkingUnlock = false;
      return;
    }
    try {
      unlocked = await dbIsUnlocked();
    } catch {
      unlocked = false;
    } finally {
      checkingUnlock = false;
    }

    // Fetch Oracle Price
    const updatePrice = async () => {
      isFetchingPrice = true;
      const p = await fetchLivePrice();
      oraclePrice = p;
      isFetchingPrice = false;
    };
    
    updatePrice();
    const interval = setInterval(updatePrice, 15000); // Every 15 seconds

    return () => clearInterval(interval);
  });

  function handleUnlock() { unlocked = true; }
  function handleConnect(data: { address: string; provider: EIP1193Provider }) { wallet = data; }
  function handleDisconnect() { wallet = null; }

  async function testIpfsUpload() {
    if (!isTauri) return;
    isUploading = true;
    ipfsCid = null;
    try {
      const record = JSON.stringify({ type: "TEST_RECEIPT", timestamp: Date.now() });
      const cid = await invoke<string>("upload_to_ipfs", { content: record });
      ipfsCid = cid;
    } catch (e) {
      alert("IPFS Upload Failed: " + e);
    } finally {
      isUploading = false;
    }
  }
</script>

<div class="h-screen w-screen bg-[#0b0b0e] text-gray-200 font-sans flex flex-col overflow-hidden selection:bg-purple-900 selection:text-white">
  
  {#if !isTauri}
    <!-- WEB LANDING PAGE -->
    <div class="flex-1 flex flex-col items-center justify-center p-4 relative overflow-hidden">
      <div class="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-[800px] h-[800px] bg-purple-900/20 blur-[120px] rounded-full pointer-events-none"></div>
      
      <div class="text-center mb-8 z-10">
        <h1 class="text-6xl font-black tracking-tighter mb-2 bg-gradient-to-br from-white to-purple-400 bg-clip-text text-transparent drop-shadow-sm">
          YONODEX
        </h1>
        <p class="text-gray-400 text-lg tracking-widest uppercase font-semibold">Sovereign P2P Exchange</p>
      </div>

      <div class="bg-[#131318]/80 backdrop-blur-xl border border-white/5 rounded-3xl p-10 max-w-2xl w-full shadow-2xl text-center z-10">
        <h2 class="text-2xl font-bold mb-3 text-white">Desktop Client Required</h2>
        <p class="text-gray-400 mb-8 max-w-md mx-auto leading-relaxed">
          You are viewing the Yonodex web gateway. To unlock encrypted local storage, connect to the P2P network via Tor, and execute trades, download the sovereign desktop client.
        </p>
        
        <div class="grid grid-cols-1 md:grid-cols-3 gap-4 mb-10">
          <div class="flex flex-col items-center p-5 bg-white/5 rounded-2xl border border-white/5 hover:bg-white/10 transition-colors">
            <span class="text-4xl mb-3">🔒</span>
            <strong class="text-white mb-1">Local Encryption</strong>
            <span class="text-xs text-gray-500 text-center">Argon2id + SQLCipher</span>
          </div>
          <div class="flex flex-col items-center p-5 bg-white/5 rounded-2xl border border-white/5 hover:bg-white/10 transition-colors">
            <span class="text-4xl mb-3">🧅</span>
            <strong class="text-white mb-1">Tor Network</strong>
            <span class="text-xs text-gray-500 text-center">Zero-knowledge P2P</span>
          </div>
          <div class="flex flex-col items-center p-5 bg-white/5 rounded-2xl border border-white/5 hover:bg-white/10 transition-colors">
            <span class="text-4xl mb-3">🤝</span>
            <strong class="text-white mb-1">Sovereign</strong>
            <span class="text-xs text-gray-500 text-center">No central servers</span>
          </div>
        </div>

        <a href="https://github.com/Izodalegend/yonodex/releases" target="_blank" rel="noreferrer" class="inline-block w-full">
          <button class="w-full bg-purple-600 hover:bg-purple-500 text-white font-bold py-4 px-6 rounded-xl transition-all shadow-lg shadow-purple-900/50 hover:shadow-purple-900/80 transform hover:-translate-y-0.5">
            Download v{version} for Windows
          </button>
        </a>
      </div>
    </div>

  {:else}
    <!-- DESKTOP TRADING TERMINAL -->
    <header class="h-14 border-b border-white/5 bg-[#0b0b0e]/90 backdrop-blur-md flex items-center justify-between px-4 shrink-0 z-50">
      <div class="flex items-center gap-8">
        <div class="flex items-center gap-2">
          <span class="text-xl font-black text-white tracking-tight">YONODEX</span>
          <span class="text-[10px] bg-purple-900/30 text-purple-400 border border-purple-500/20 px-1.5 py-0.5 rounded font-mono">v{version}</span>
        </div>
        <nav class="hidden md:flex gap-6 text-sm font-medium text-gray-400">
          <a href="#" class="text-white border-b-2 border-purple-500 py-3">Spot</a>
          <a href="#" class="hover:text-white transition-colors py-3">Perpetuals</a>
          <a href="#" class="hover:text-white transition-colors py-3">Earn</a>
        </nav>
      </div>
      
      <div class="flex items-center gap-4">
        {#if isTauri}
          <div class="scale-90 origin-right"><TorStatus /></div>
        {/if}
        
        <button 
          class="text-xs text-gray-500 hover:text-purple-400 transition-colors font-mono"
          onclick={testIpfsUpload}
          disabled={isUploading}
        >
          {isUploading ? "[Uploading...]" : "[Test IPFS]"}
        </button>

        <WalletConnect onconnect={handleConnect} ondisconnect={handleDisconnect} />
      </div>
    </header>

    {#if ipfsCid}
      <div class="bg-green-900/20 border-b border-green-700/30 text-green-400 text-xs px-4 py-1.5 text-center font-mono">
        CID: <span class="select-all">{ipfsCid}</span>
      </div>
    {/if}

    {#if checkingUnlock}
      <div class="flex-1 flex items-center justify-center bg-[#0b0b0e]">
        <div class="w-8 h-8 border-4 border-purple-500 border-t-transparent rounded-full animate-spin"></div>
      </div>
    {:else if !unlocked}
      <div class="flex-1 flex items-center justify-center p-4 bg-[#0b0b0e]">
        <div class="bg-[#131318] border border-white/5 rounded-2xl p-8 max-w-md w-full shadow-2xl">
          <Unlock onunlock={handleUnlock} />
        </div>
      </div>
    {:else}
      <main class="flex-1 flex overflow-hidden bg-[#0b0b0e]">
        <!-- Left Sidebar -->
        <aside class="w-14 border-r border-white/5 bg-[#0b0b0e] flex flex-col items-center py-4 gap-6 shrink-0 z-40">
          <button class="text-purple-400 p-2 rounded-xl bg-purple-900/20 border border-purple-500/20">
            <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M3 12l2-2m0 0l7-7 7 7M5 10v10a1 1 0 001 1h3m10-11l2 2m-2-2v10a1 1 0 01-1 1h-3m-6 0a1 1 0 001-1v-4a1 1 0 011-1h2a1 1 0 011 1v4a1 1 0 001 1m-6 0h6"></path></svg>
          </button>
          <button class="text-gray-600 hover:text-gray-300 p-2 transition-colors">
            <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 8c-1.657 0-3 .895-3 2s1.343 2 3 2 3 .895 3 2-1.343 2-3 2m0-8c1.11 0 2.08.402 2.599 1M12 8V7m0 1v8m0 0v1m0-1c-1.11 0-2.08-.402-2.599-1M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
          </button>
          <button class="text-gray-600 hover:text-gray-300 p-2 transition-colors">
            <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2M9 5a2 2 0 002 2h2a2 2 0 002-2M9 5a2 2 0 012-2h2a2 2 0 012 2"></path></svg>
          </button>
        </aside>

        <!-- Center Panel -->
        <div class="flex-1 flex flex-col min-w-0">
          
          <!-- Chart Area -->
          <div class="flex-1 border-b border-white/5 p-4 flex flex-col relative min-h-[300px]">
            <div class="flex justify-between items-center mb-4 z-10">
              <div class="flex items-center gap-3">
                <h2 class="text-2xl font-bold text-white tracking-tight">ETH / USDC</h2>
                <span class="text-green-400 text-sm font-mono bg-green-900/20 px-2 py-1 rounded">+2.45%</span>
              </div>
              <div class="flex gap-2">
                {#each ["1m", "5m", "15m", "1H", "4H", "1D"] as tf}
                  <span class="text-xs font-semibold px-3 py-1.5 rounded-lg cursor-pointer {tf === '15m' ? 'bg-purple-600 text-white' : 'text-gray-500 hover:bg-white/5'}">{tf}</span>
                {/each}
              </div>
            </div>
            
            <!-- Chart Placeholder -->
            <div class="flex-1 flex items-center justify-center rounded-xl bg-gradient-to-b from-[#131318] to-[#0b0b0e] border border-white/5 relative overflow-hidden">
              <div class="absolute inset-0 opacity-10" style="background-image: linear-gradient(#ffffff 1px, transparent 1px), linear-gradient(90deg, #ffffff 1px, transparent 1px); background-size: 40px 40px;"></div>
              
              <svg class="absolute inset-0 w-full h-full opacity-60" preserveAspectRatio="none" viewBox="0 0 100 100">
                <path d="M0,80 Q10,70 20,50 T40,40 T60,60 T80,20 T100,10" fill="none" stroke="#22c55e" stroke-width="1.5" stroke-linecap="round" />
                <path d="M0,90 Q15,85 30,65 T50,75 T70,50 T100,30" fill="none" stroke="#a78bfa" stroke-width="1.5" stroke-linecap="round" />
              </svg>
              
              <div class="z-10 bg-[#0b0b0e]/80 backdrop-blur px-4 py-2 rounded-lg border border-white/10 text-gray-400 text-xs font-mono flex items-center gap-2">
                {#if isFetchingPrice}
                  <div class="w-3 h-3 border-2 border-purple-500 border-t-transparent rounded-full animate-spin"></div>
                  Fetching Oracle...
                {:else}
                  Live Oracle Price: ${oraclePrice}
                {/if}
              </div>
            </div>
          </div>

          <!-- Bottom Section -->
          <div class="h-[340px] flex shrink-0">
            
            <!-- Order Book (Fixed Layout) -->
            <div class="flex-1 border-r border-white/5 flex flex-col p-2 min-w-0">
              <div class="grid grid-cols-3 text-xs text-gray-500 mb-2 px-3 font-semibold tracking-wider uppercase text-[10px] gap-2">
                <span>Price (USDC)</span><span class="text-right">Amount (ETH)</span><span class="text-right">Total</span>
              </div>
              
              <!-- Asks (Sells) -->
              <div class="flex-1 flex flex-col justify-end text-xs font-mono gap-0.5">
                {#each asks as ask}
                  <div class="grid grid-cols-3 text-red-400 px-3 py-1 relative group cursor-pointer gap-2">
                    <div class="absolute right-0 top-0 h-full bg-red-500/5 w-1/3 z-0 transition-all group-hover:bg-red-500/10"></div>
                    <span class="z-10 truncate">{ask.price}</span><span class="text-right z-10 truncate">{ask.amount}</span><span class="text-gray-500 text-right z-10 truncate">{ask.total}</span>
                  </div>
                {/each}
              </div>

              <div class="py-2 text-center text-xl font-bold text-white border-y border-white/5 my-2 tabular-nums">
                {oraclePrice}
              </div>

              <!-- Bids (Buys) -->
              <div class="flex-1 flex flex-col justify-start text-xs font-mono gap-0.5">
                {#each bids as bid}
                  <div class="grid grid-cols-3 text-green-400 px-3 py-1 relative group cursor-pointer gap-2">
                    <div class="absolute right-0 top-0 h-full bg-green-500/5 w-1/4 z-0 transition-all group-hover:bg-green-500/10"></div>
                    <span class="z-10 truncate">{bid.price}</span><span class="text-right z-10 truncate">{bid.amount}</span><span class="text-gray-500 text-right z-10 truncate">{bid.total}</span>
                  </div>
                {/each}
              </div>
            </div>

            <!-- Order Entry -->
            <div class="w-80 p-4 border-r border-white/5 flex flex-col bg-[#0b0b0e]">
              <div class="flex bg-[#131318] p-1 rounded-xl mb-4 border border-white/5">
                <button class="flex-1 py-2 text-sm font-bold text-green-400 bg-green-900/20 rounded-lg transition-colors">Buy</button>
                <button class="flex-1 py-2 text-sm font-bold text-gray-500 hover:text-white transition-colors">Sell</button>
              </div>
              
              <div class="flex-1 flex flex-col gap-3">
                <div class="bg-[#131318] border border-white/5 rounded-xl p-3 flex justify-between items-center">
                  <span class="text-xs text-gray-500 font-semibold uppercase">Price</span>
                  <span class="font-mono text-sm text-white font-semibold">Market</span>
                </div>
                <div class="bg-[#131318] border border-white/5 rounded-xl p-3 flex justify-between items-center">
                  <span class="text-xs text-gray-500 font-semibold uppercase">Amount</span>
                  <span class="font-mono text-sm text-gray-600">0.00 ETH</span>
                </div>
                
                <div class="mt-auto pt-4">
                  {#if wallet}
                    <button class="w-full bg-purple-600 hover:bg-purple-500 text-white font-bold py-3.5 rounded-xl transition-all shadow-lg shadow-purple-900/30 transform hover:-translate-y-0.5">
                      Place Order
                    </button>
                  {:else}
                    <button class="w-full bg-green-500 hover:bg-green-400 text-black font-bold py-3.5 rounded-xl transition-all shadow-lg shadow-green-900/30 transform hover:-translate-y-0.5 flex items-center justify-center gap-2">
                      <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 15v2m-6 4h12a2 2 0 002-2v-6a2 2 0 00-2-2H6a2 2 0 00-2 2v6a2 2 0 002 2zm10-10V7a4 4 0 00-8 0v4h8z"></path></svg>
                      Connect Wallet
                    </button>
                  {/if}
                </div>
              </div>
            </div>

            <!-- Right Panel (Portfolio & History) -->
            <div class="w-80 bg-[#0b0b0e] p-4 flex flex-col overflow-y-auto border-l border-white/5">
              <div class="mb-6">
                <h3 class="text-xs font-bold text-gray-500 uppercase tracking-wider mb-3">Portfolio</h3>
                <div class="bg-[#131318] border border-white/5 rounded-xl p-4">
                  {#if wallet}<Portfolio address={wallet.address} />{:else}<p class="text-xs text-gray-600 text-center font-mono">No wallet connected</p>{/if}
                </div>
              </div>
              
              <div class="flex-1 flex flex-col min-h-0">
                <h3 class="text-xs font-bold text-gray-500 uppercase tracking-wider mb-3">Recent Trades</h3>
                <div class="flex-1 bg-[#131318] border border-white/5 rounded-xl p-4">
                  {#if wallet}<TradeHistory address={wallet.address} />{:else}<p class="text-xs text-gray-600 text-center font-mono mt-4">No history</p>{/if}
                </div>
              </div>
            </div>

          </div>
        </div>
      </main>
    {/if}
  {/if}

  <footer class="h-8 bg-[#0b0b0e] border-t border-white/5 flex items-center justify-between px-4 text-[10px] text-gray-600 shrink-0 z-50 font-mono">
    <div class="flex items-center gap-2">
      {#if isTauri}
        <span class="w-1.5 h-1.5 rounded-full bg-purple-500 shadow-[0_0_5px_rgba(167,139,250,0.8)]"></span>
        <span>Desktop Mode</span>
      {:else}
        <span>Web Gateway Mode</span>
      {/if}
    </div>
    <div class="flex gap-4">
      <span>AGPL-3.0</span>
      <span>v{version}</span>
    </div>
  </footer>
</div>
