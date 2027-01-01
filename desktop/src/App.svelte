<script lang="ts">
  import { onMount, onDestroy } from "svelte";
  import { invoke } from "@tauri-apps/api/core";
  import { createChart, ColorType, type IChartApi, type ISeriesApi, type Time } from "lightweight-charts";
  import WalletConnect from "./lib/WalletConnect.svelte";
  import Portfolio from "./lib/Portfolio.svelte";
  import TradeHistory from "./lib/TradeHistory.svelte";
  import TorStatus from "./lib/TorStatus.svelte";
  import Unlock from "./lib/Unlock.svelte";
  import { dbIsUnlocked } from "./db";
  import type { EIP1193Provider } from "./wallet";
  import { fetchLivePrice, generateWarmupHistory } from "./oracle";
  import { check } from "@tauri-apps/plugin-updater";

  const version = "0.1.9";
  const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

  let unlocked = $state(false);
  let checkingUnlock = $state(true);
  let wallet = $state<{ address: string; provider: EIP1193Provider } | null>(null);

  let ipfsCid = $state<string | null>(null);
  let isUploading = $state(false);

  let oraclePrice = $state("0.00");
  let settlementPrice = $state("—");
  let settlementAge = $state<number | null>(null);
  let displaySource = $state<"coinbase" | "chainlink-direct" | "fallback">("fallback");
  // Auto-updater state
  let updateVersion = $state<string | null>(null);
  let isUpdating = $state(false);
  let updateInstalled = $state(false);
  let updateProgress = $state("");
  let updateError = $state<string | null>(null);
  let pendingUpdate: any = null; // not $state — Update object holds native proxies
  let isFetchingPrice = $state(false);

  let orderSide = $state<"Buy" | "Sell">("Buy");
  let orderPrice = $state("");
  let orderAmount = $state("");
  let isPlacingOrder = $state(false);

  let localOwner = $state<string | null>(null);

  type BookRow = { id: string; owner: string; price: string; amount: string; total: string };
  let asks = $state<BookRow[]>([]);
  let bids = $state<BookRow[]>([]);

  type TradeRow = {
    id: string;
    price: string;
    amount: string;
    pair: string;
    buyer: string;
    seller: string;
    created_at: number;
    signed: boolean;
  };
  let trades = $state<TradeRow[]>([]);

  let chartContainer = $state<HTMLDivElement>();
  let chart = $state<IChartApi | null>(null);
  let priceSeries = $state<ISeriesApi<"Area"> | null>(null);
  let priceHistory: { time: Time; value: number }[] = [];
  let warmupSeeded = false;

  $effect(() => {
    if (chartContainer && !chart) {
      chart = createChart(chartContainer, {
        layout: {
          background: { type: ColorType.Solid, color: "transparent" },
          textColor: "#6b7280",
          fontFamily: "ui-monospace, monospace",
        },
        grid: {
          vertLines: { color: "rgba(255,255,255,0.03)" },
          horzLines: { color: "rgba(255,255,255,0.03)" },
        },
        rightPriceScale: { borderColor: "rgba(255,255,255,0.06)" },
        timeScale: {
          borderColor: "rgba(255,255,255,0.06)",
          timeVisible: true,
          secondsVisible: false,
        },
        crosshair: { mode: 0 },
        autoSize: true,
      });
      priceSeries = chart.addAreaSeries({
        lineColor: "#a78bfa",
        topColor: "rgba(167,139,250,0.25)",
        bottomColor: "rgba(167,139,250,0)",
        lineWidth: 2,
      });
      if (priceHistory.length > 0) {
        priceSeries.setData(priceHistory);
      }
    }
  });

  function pushPrice(priceStr: string) {
    const value = Number(priceStr.replace(/,/g, ""));
    if (!isFinite(value)) return;
    const now = Math.floor(Date.now() / 1000) as Time;
    if (priceHistory.length > 0 && priceHistory[priceHistory.length - 1].time === now) {
      priceHistory[priceHistory.length - 1] = { time: now, value };
    } else {
      priceHistory.push({ time: now, value });
    }
    if (priceHistory.length > 120) priceHistory.shift();
    if (priceSeries) priceSeries.setData(priceHistory);
  }

  async function fetchOrderBook() {
    if (!isTauri) return;
    try {
      const raw = await invoke<any[]>("order_list", {});
      const orders = (raw || []).map((o: any) => (o && o.order ? o.order : o));
      const live = orders.filter((o: any) => !o?.tombstone);
      const buys = live.filter((o: any) => String(o?.side || "").toLowerCase() === "buy");
      const sells = live.filter((o: any) => String(o?.side || "").toLowerCase() === "sell");

      if (!localOwner && live.length > 0) {
        localOwner = String(live[0]?.owner || "");
      }

      const toRow = (o: any): BookRow => {
        const rawPrice = o.price;
        const p = Number(rawPrice);
        const a = Number(o.amount || o.quantity || 0);
        const priceDisplay = isFinite(p) && p > 0
          ? p.toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })
          : "Market";
        const totalDisplay = isFinite(p) && p > 0 && a > 0
          ? (p * a).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })
          : "—";
        return {
          id: String(o.id || ""),
          owner: String(o.owner || ""),
          price: priceDisplay,
          amount: a ? a.toFixed(4) : "0.0000",
          total: totalDisplay,
        };
      };

      asks = sells.map(toRow)
        .sort((x, y) => Number(x.price.replace(/,/g, "")) - Number(y.price.replace(/,/g, "")))
        .slice(0, 8);
      bids = buys.map(toRow)
        .sort((x, y) => Number(y.price.replace(/,/g, "")) - Number(x.price.replace(/,/g, "")))
        .slice(0, 8);
    } catch (e) {
      console.warn("order_list failed, keeping empty book:", e);
    }
  }

  async function fetchTrades() {
    if (!isTauri) return;
    try {
      const raw = await invoke<any[]>("trade_list", {});
      trades = (raw || []).map((t: any) => ({
        id: String(t.id || ""),
        price: String(t.price || "0"),
        amount: String(t.amount || "0"),
        pair: String(t.pair || "ETH/USDC"),
        buyer: String(t.buyer_owner || ""),
        seller: String(t.seller_owner || ""),
        created_at: Number(t.created_at || 0),
        signed: Boolean(t.buyer_signature && t.seller_signature),
      }));
    } catch (e) {
      console.warn("trade_list failed, keeping empty:", e);
    }
  }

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
	
    // Check for updates in the background (non-blocking)
    checkForUpdates();
	

    const updatePrice = async () => {
      isFetchingPrice = true;
      try {
        const snap = await fetchLivePrice();
        oraclePrice = snap.display;
        settlementPrice = snap.settlement;
        settlementAge = snap.settlementAgeSeconds;
        displaySource = snap.displaySource;

        if (!warmupSeeded) {
          const anchor = Number(snap.display.replace(/,/g, ""));
          if (isFinite(anchor) && anchor > 0) {
            const warmup = generateWarmupHistory(anchor, 20, 15);
            for (const p of warmup) {
              priceHistory.push({ time: p.time as Time, value: p.value });
            }
            warmupSeeded = true;
          }
        }

        pushPrice(snap.display);
      } catch (e) {
        console.warn("Oracle update failed:", e);
      } finally {
        isFetchingPrice = false;
      }
    };
    await updatePrice();
    const priceInterval = setInterval(updatePrice, 15000);

    await fetchOrderBook();
    const bookInterval = setInterval(fetchOrderBook, 10000);

    await fetchTrades();
    const tradeInterval = setInterval(fetchTrades, 10000);

      onDestroy(() => {
      clearInterval(priceInterval);
      clearInterval(bookInterval);
      clearInterval(tradeInterval);
    });
  });

  onDestroy(() => {
    if (chart) chart.remove();
  });

  function handleUnlock() { unlocked = true; }
  function handleConnect(data: { address: string; provider: EIP1193Provider }) { wallet = data; }
  function handleDisconnect() { wallet = null; }

  async function placeOrder() {
    if (!isTauri) {
      alert("Trading requires the desktop client.");
      return;
    }
    if (!orderAmount || Number(orderAmount) <= 0) {
      alert("Enter a valid amount.");
      return;
    }
    isPlacingOrder = true;
    try {
      // If Price is blank, substitute the live oracle spot price.
      // This makes "Market" orders work as limit orders at current spot.
      let effectivePrice = String(orderPrice).trim();
      if (effectivePrice === "") {
        effectivePrice = String(oraclePrice).replace(/,/g, "");
        if (!effectivePrice || Number(effectivePrice) <= 0) {
          alert("Price unavailable — enter a limit price or wait for oracle.");
          isPlacingOrder = false;
          return;
        }
      }

      const expiry = Math.floor(Date.now() / 1000) + 86400;

      const result = await invoke<any>("order_create", {
        side: String(orderSide).toLowerCase(),
        pair: "ETH/USDC",
        price: effectivePrice,
        amount: String(orderAmount),
        expiry: Number(expiry),
      });

      const owner = result?.owner ?? result?.order?.owner;
      if (owner && !localOwner) localOwner = String(owner);

      const id =
        result?.id ??
        result?.order_id ??
        result?.order?.id ??
        result?.payload?.id ??
        "(no id field)";

      alert("✅ Order signed by Rust backend!\nID: " + id);
      orderAmount = "";
      await fetchOrderBook();
    } catch (e) {
      alert("Order failed: " + e);
    } finally {
      isPlacingOrder = false;
    }
  }

  async function cancelOrder(orderId: string) {
    if (!isTauri) return;
    try {
      await invoke("order_cancel", { orderId });
      await fetchOrderBook();
    } catch (e) {
      alert("Cancel failed: " + e);
    }
  }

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

  function ageLabel(): string {
    if (settlementAge === null) return "";
    if (settlementAge < 60) return `${settlementAge}s ago`;
    if (settlementAge < 3600) return `${Math.floor(settlementAge / 60)}m ago`;
    if (settlementAge < 86400) return `${Math.floor(settlementAge / 3600)}h ago`;
    return `${Math.floor(settlementAge / 86400)}d ago`;
  }
    async function checkForUpdates() {
    if (!isTauri) return;
    try {
      const update = await check();
      if (update) {
        pendingUpdate = update;
        updateVersion = update.version;
      }
    } catch (e) {
      console.warn("Update check failed:", e);
    }
  }

  async function installUpdate() {
    if (!pendingUpdate) return;
    isUpdating = true;
    updateError = null;
    updateProgress = "Starting...";
    try {
      let downloaded = 0;
      let contentLength = 0;
      await pendingUpdate.downloadAndInstall((event: any) => {
        if (event.event === "Started") {
          contentLength = event.data?.contentLength ?? 0;
          updateProgress = "Downloading...";
        } else if (event.event === "Progress") {
          downloaded += event.data?.chunkLength ?? 0;
          if (contentLength > 0) {
            const pct = Math.round((downloaded / contentLength) * 100);
            updateProgress = `Downloading... ${pct}%`;
          }
        } else if (event.event === "Finished") {
          updateProgress = "Installing...";
        }
      });
      updateInstalled = true;
      updateProgress = "Installed";
    } catch (e) {
      updateError = e instanceof Error ? e.message : String(e);
    } finally {
      isUpdating = false;
    }
  }
</script>

<div class="h-screen w-screen bg-[#0b0b0e] text-gray-200 font-sans flex flex-col overflow-hidden selection:bg-purple-900 selection:text-white">
  {#if !isTauri}
    <div class="flex-1 flex flex-col items-center justify-center p-4 relative overflow-hidden">
      <div class="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-[800px] h-[800px] bg-purple-900/20 blur-[120px] rounded-full pointer-events-none"></div>
      <div class="text-center mb-8 z-10">
        <h1 class="text-6xl font-black tracking-tighter mb-2 bg-gradient-to-br from-white to-purple-400 bg-clip-text text-transparent drop-shadow-sm">YONODEX</h1>
        <p class="text-gray-400 text-lg tracking-widest uppercase font-semibold">Sovereign P2P Exchange</p>
      </div>
      <div class="bg-[#131318]/80 backdrop-blur-xl border border-white/5 rounded-3xl p-10 max-w-2xl w-full shadow-2xl text-center z-10">
        <h2 class="text-2xl font-bold mb-3 text-white">Desktop Client Required</h2>
        <p class="text-gray-400 mb-8 max-w-md mx-auto leading-relaxed">To unlock encrypted local storage, connect to the P2P network via Tor, and execute trades, download the sovereign desktop client.</p>
        <a href="https://github.com/Izodalegend/yonodex/releases" target="_blank" rel="noreferrer" class="inline-block w-full">
          <button class="w-full bg-purple-600 hover:bg-purple-500 text-white font-bold py-4 px-6 rounded-xl transition-all shadow-lg shadow-purple-900/50 hover:shadow-purple-900/80 transform hover:-translate-y-0.5">Download v{version} for Windows</button>
        </a>
      </div>
    </div>
  {:else}
    <header class="h-14 border-b border-white/5 bg-[#0b0b0e]/90 backdrop-blur-md flex items-center justify-between px-4 shrink-0 z-50">
      <div class="flex items-center gap-8">
        <div class="flex items-center gap-2">
          <span class="text-xl font-black text-white tracking-tight">YONODEX</span>
          <span class="text-[10px] bg-purple-900/30 text-purple-400 border border-purple-500/20 px-1.5 py-0.5 rounded font-mono">v{version}</span>
        </div>
                <nav class="hidden md:flex gap-6 text-sm font-medium text-gray-400">
          <!-- svelte-ignore a11y_invalid_attribute -->
          <a href="#" class="text-white border-b-2 border-purple-500 py-3">Spot</a>
          <span
            class="py-3 cursor-not-allowed opacity-40 select-none"
            title="Coming in v2 — Perpetuals requires an oracle funding-rate engine and liquidation module"
          >Perpetuals</span>
          <span
            class="py-3 cursor-not-allowed opacity-40 select-none"
            title="Coming in v2 — Earn requires AMM liquidity pools"
          >Earn</span>
        </nav>
      </div>
      <div class="flex items-center gap-4">
        {#if isTauri}<div class="scale-90 origin-right"><TorStatus /></div>{/if}
        <button class="text-xs text-gray-500 hover:text-purple-400 transition-colors font-mono" onclick={testIpfsUpload} disabled={isUploading}>
          {isUploading ? "[Uploading...]" : "[Test IPFS]"}
        </button>
        <WalletConnect onconnect={handleConnect} ondisconnect={handleDisconnect} />
      </div>
    </header>

    {#if ipfsCid}
      <div class="bg-green-900/20 border-b border-green-700/30 text-green-400 text-xs px-4 py-1.5 text-center font-mono">CID: <span class="select-all">{ipfsCid}</span></div>
    {/if}
	    {#if updateVersion}
      <div class="bg-purple-900/20 border-b border-purple-700/30 px-4 py-2 flex items-center justify-between text-xs font-mono">
        <span class="text-purple-300">
          {#if isUpdating}
            {updateProgress || "Updating..."}
          {:else if updateError}
            Update failed: {updateError}
          {:else if updateInstalled}
            Update installed — close and reopen Yonodex
          {:else}
            Update v{updateVersion} available
          {/if}
        </span>
        {#if !isUpdating && !updateInstalled}
          <button onclick={installUpdate} class="bg-purple-600 hover:bg-purple-500 text-white px-3 py-1 rounded text-xs font-bold">
            Install Update
          </button>
        {/if}
      </div>
    {/if}

    {#if checkingUnlock}
      <div class="flex-1 flex items-center justify-center bg-[#0b0b0e]"><div class="w-8 h-8 border-4 border-purple-500 border-t-transparent rounded-full animate-spin"></div></div>
    {:else if !unlocked}
      <div class="flex-1 flex items-center justify-center p-4 bg-[#0b0b0e]"><div class="bg-[#131318] border border-white/5 rounded-2xl p-8 max-w-md w-full shadow-2xl"><Unlock onunlock={handleUnlock} /></div></div>
    {:else}
      <main class="flex-1 flex overflow-hidden bg-[#0b0b0e]">
        <aside class="w-14 border-r border-white/5 bg-[#0b0b0e] flex flex-col items-center py-4 gap-6 shrink-0 z-40">
          <button aria-label="Home" class="text-purple-400 p-2 rounded-xl bg-purple-900/20 border border-purple-500/20">
            <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M3 12l2-2m0 0l7-7 7 7M5 10v10a1 1 0 001 1h3m10-11l2 2m-2-2v10a1 1 0 01-1 1h-3m-6 0a1 1 0 001-1v-4a1 1 0 011-1h2a1 1 0 011 1v4a1 1 0 001 1m-6 0h6"></path>
            </svg>
          </button>
        </aside>

        <div class="flex-1 flex flex-col min-w-0">
          <!-- Chart Area -->
          <div class="flex-1 border-b border-white/5 p-4 flex flex-col relative min-h-[300px]">
            <div class="flex justify-between items-center mb-4 z-10">
              <div class="flex items-center gap-3">
                <h2 class="text-2xl font-bold text-white tracking-tight">ETH / USDC</h2>
                <span class="text-green-400 text-xs font-mono bg-green-900/20 px-2 py-1 rounded border border-green-700/30">● LIVE</span>
                <span class="text-[10px] font-mono text-gray-500">
                  display: {displaySource}
                </span>
              </div>
              <div class="text-xs font-mono text-gray-400 flex items-center gap-3">
                {#if isFetchingPrice}
                  <div class="w-3 h-3 border-2 border-purple-500 border-t-transparent rounded-full animate-spin"></div>
                  Fetching...
                {:else}
                  <span>Display: <span class="text-white font-semibold">${oraclePrice}</span></span>
                  <span class="text-gray-600">·</span>
                  <span class="text-gray-400">
                    Chainlink: <span class="text-gray-300">${settlementPrice}</span>
                    {#if settlementAge !== null}<span class="text-gray-600"> ({ageLabel()})</span>{/if}
                  </span>
                {/if}
              </div>
            </div>
            <div class="flex-1 relative rounded-xl overflow-hidden border border-white/5 bg-gradient-to-b from-[#131318] to-[#0b0b0e]">
              <div bind:this={chartContainer} class="absolute inset-0"></div>
            </div>
          </div>

          <!-- Bottom Section -->
          <div class="h-[340px] flex shrink-0">
            <!-- Order Book -->
            <div class="flex-1 border-r border-white/5 flex flex-col p-2 min-w-0">
              <div class="flex text-xs text-gray-500 mb-2 px-3 font-semibold tracking-wider uppercase text-[10px]">
                <span class="w-1/3 text-left">Price</span>
                <span class="w-1/3 text-right">Amount</span>
                <span class="w-1/3 text-right">Total</span>
              </div>

              <div class="flex-1 flex flex-col justify-end text-xs font-mono gap-0.5 min-h-0">
                {#if asks.length === 0}
                  <div class="text-center text-gray-600 text-[10px] py-2">No sell orders</div>
                {:else}
                  {#each asks as ask}
                    <div class="flex items-center px-3 py-1 relative group hover:bg-white/5">
                      <div class="absolute right-0 top-0 h-full bg-red-500/5 w-1/3 z-0 transition-all group-hover:bg-red-500/10"></div>
                      <span class="w-1/3 z-10 truncate text-red-400">{ask.price}</span>
                      <span class="w-1/3 text-right z-10 truncate text-red-400">{ask.amount}</span>
                      <span class="w-1/3 text-right z-10 truncate text-gray-500">{ask.total}</span>
                      {#if localOwner && ask.owner === localOwner}
                        <button
                          aria-label="Cancel order"
                          onclick={() => cancelOrder(ask.id)}
                          class="ml-2 z-10 text-[10px] text-gray-500 hover:text-red-400 transition-colors font-bold"
                          title="Cancel this order"
                        >×</button>
                      {/if}
                    </div>
                  {/each}
                {/if}
              </div>

              <div class="py-2 text-center text-xl font-bold text-white border-y border-white/5 my-2 tabular-nums">{oraclePrice}</div>

              <div class="flex-1 flex flex-col justify-start text-xs font-mono gap-0.5 min-h-0">
                {#if bids.length === 0}
                  <div class="text-center text-gray-600 text-[10px] py-2">No buy orders</div>
                {:else}
                  {#each bids as bid}
                    <div class="flex items-center px-3 py-1 relative group hover:bg-white/5">
                      <div class="absolute right-0 top-0 h-full bg-green-500/5 w-1/4 z-0 transition-all group-hover:bg-green-500/10"></div>
                      <span class="w-1/3 z-10 truncate text-green-400">{bid.price}</span>
                      <span class="w-1/3 text-right z-10 truncate text-green-400">{bid.amount}</span>
                      <span class="w-1/3 text-right z-10 truncate text-gray-500">{bid.total}</span>
                      {#if localOwner && bid.owner === localOwner}
                        <button
                          aria-label="Cancel order"
                          onclick={() => cancelOrder(bid.id)}
                          class="ml-2 z-10 text-[10px] text-gray-500 hover:text-red-400 transition-colors font-bold"
                          title="Cancel this order"
                        >×</button>
                      {/if}
                    </div>
                  {/each}
                {/if}
              </div>
            </div>

            <!-- Order Entry -->
            <div class="w-80 p-4 border-r border-white/5 flex flex-col bg-[#0b0b0e]">
              <div class="flex bg-[#131318] p-1 rounded-xl mb-4 border border-white/5">
                <button
                  onclick={() => (orderSide = "Buy")}
                  class="flex-1 py-2 text-sm font-bold rounded-lg transition-colors {orderSide === 'Buy' ? 'text-green-400 bg-green-900/20' : 'text-gray-500 hover:text-white'}"
                >
                  Buy
                </button>
                <button
                  onclick={() => (orderSide = "Sell")}
                  class="flex-1 py-2 text-sm font-bold rounded-lg transition-colors {orderSide === 'Sell' ? 'text-red-400 bg-red-900/20' : 'text-gray-500 hover:text-white'}"
                >
                  Sell
                </button>
              </div>

              <div class="flex-1 flex flex-col gap-3">
                <label class="bg-[#131318] border border-white/5 rounded-xl p-3 flex justify-between items-center cursor-text focus-within:border-purple-500/60 transition-colors">
                  <span class="text-xs text-gray-500 font-semibold uppercase">Price</span>
                  <input
                    type="text"
                    bind:value={orderPrice}
                    class="bg-transparent text-right font-mono text-sm text-white font-semibold outline-none flex-1 ml-3 min-w-0 placeholder:text-gray-500"
                    placeholder="Market"
                  />
                </label>

                <label class="bg-[#131318] border border-white/5 rounded-xl p-3 flex justify-between items-center cursor-text focus-within:border-purple-500/60 transition-colors">
                  <span class="text-xs text-gray-500 font-semibold uppercase">Amount</span>
                  <input
                    type="number"
                    step="any"
                    min="0"
                    bind:value={orderAmount}
                    class="bg-transparent text-right font-mono text-sm text-white outline-none flex-1 ml-3 min-w-0 placeholder:text-gray-500"
                    placeholder="0.00 ETH"
                  />
                </label>

                <div class="mt-auto pt-4">
                  <button
                    onclick={placeOrder}
                    disabled={isPlacingOrder}
                    class="w-full font-bold py-3.5 rounded-xl transition-all shadow-lg transform hover:-translate-y-0.5 disabled:opacity-50 flex items-center justify-center text-white {orderSide === 'Buy' ? 'bg-green-600 hover:bg-green-500 shadow-green-900/30' : 'bg-red-600 hover:bg-red-500 shadow-red-900/30'}"
                  >
                    {isPlacingOrder ? "Signing..." : `Place ${orderSide} Order`}
                  </button>
                </div>
              </div>
            </div>

            <!-- Right Panel -->
            <div class="w-80 bg-[#0b0b0e] p-4 flex flex-col overflow-y-auto border-l border-white/5">
              <div class="mb-6">
                <h3 class="text-xs font-bold text-gray-500 uppercase tracking-wider mb-3">Portfolio</h3>
                <div class="bg-[#131318] border border-white/5 rounded-xl p-4">
                  {#if wallet}
                    <Portfolio address={wallet.address} />
                  {:else}
                    <p class="text-xs text-gray-600 text-center font-mono">No wallet connected</p>
                  {/if}
                </div>
              </div>
              <div class="flex-1 flex flex-col min-h-0">
                <h3 class="text-xs font-bold text-gray-500 uppercase tracking-wider mb-3">Recent Trades</h3>
                <div class="flex-1 bg-[#131318] border border-white/5 rounded-xl p-4 overflow-y-auto">
                  {#if trades.length === 0}
                    {#if wallet}
                      <TradeHistory address={wallet.address} />
                    {:else}
                      <p class="text-xs text-gray-600 text-center font-mono mt-4">No history</p>
                    {/if}
                  {:else}
                    <div class="flex flex-col gap-1.5">
                      {#each trades.slice().reverse().slice(0, 20) as t}
                        <div class="flex items-center justify-between text-[11px] font-mono border-b border-white/5 pb-1.5">
                          <div class="flex flex-col min-w-0">
                            <span class="text-white truncate">
                              {Number(t.price).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}
                              <span class="text-gray-500"> × {Number(t.amount).toFixed(4)}</span>
                            </span>
                            <span class="text-[9px] text-gray-600">{t.pair}</span>
                          </div>
                          <div class="flex flex-col items-end">
                            {#if t.signed}
                              <span class="text-green-400 text-[10px]">✓ signed</span>
                            {:else}
                              <span class="text-yellow-500 text-[10px]">pending</span>
                            {/if}
                            <span class="text-[9px] text-gray-600">
                              {new Date(t.created_at * 1000).toLocaleTimeString()}
                            </span>
                          </div>
                        </div>
                      {/each}
                    </div>
                  {/if}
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
    <div class="flex gap-4"><span>AGPL-3.0</span><span>v{version}</span></div>
  </footer>
</div>