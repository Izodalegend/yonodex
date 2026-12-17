<script lang="ts">
  import { onMount } from "svelte";
  import { EthereumProvider } from "@walletconnect/ethereum-provider";
  import type { EIP1193Provider } from "../wallet";

  let {
    onconnect,
    ondisconnect,
  }: {
    onconnect?: (data: { address: string; provider: EIP1193Provider }) => void;
    ondisconnect?: () => void;
  } = $props();

  let connecting = $state(false);
  let error = $state<string | null>(null);
  let connected = $state<{ address: string } | null>(null);
  let wcProvider: InstanceType<typeof EthereumProvider> | null = null;

  // We will use a placeholder Project ID for now. 
  // In production, you must get a free one from cloud.reown.com
  const PROJECT_ID = "334b7ded8ae2ecbc24e9068435cf38c3"; 

  async function connect() {
    connecting = true;
    error = null;
    try {
      if (!wcProvider) {
        wcProvider = await EthereumProvider.init({
          projectId: PROJECT_ID,
          chains: [11155111], // Sepolia
          optionalChains: [421614], // Arbitrum Sepolia
          showQrModal: true,
          metadata: {
            name: "Yonodex",
            description: "Sovereign Decentralized Exchange",
            url: "https://yonodex.com",
            icons: ["https://yonodex.com/icon.png"],
          },
        });
      }

      // This triggers the QR code modal
      await wcProvider.connect();
      
      const accounts = wcProvider.accounts;
      if (accounts.length === 0) throw new Error("No accounts found");

      connected = { address: accounts[0] };
      onconnect?.({ address: accounts[0], provider: wcProvider as unknown as EIP1193Provider });
    } catch (e) {
      console.error(e);
      error = e instanceof Error ? e.message : "Failed to connect";
    } finally {
      connecting = false;
    }
  }

  async function disconnect() {
    if (wcProvider) {
      await wcProvider.disconnect();
    }
    connected = null;
    wcProvider = null;
    ondisconnect?.();
  }

  function shorten(addr: string) {
    return addr.slice(0, 6) + "..." + addr.slice(-4);
  }
</script>

<div class="relative flex items-center gap-3">
  {#if connected}
    <div class="flex items-center gap-2 bg-[#1a1a1f] border border-[#2a2a32] rounded-full px-3 py-1.5">
      <span class="w-2 h-2 rounded-full bg-green-500 shadow-[0_0_5px_rgba(34,197,94,0.5)]"></span>
      <span class="text-sm font-mono text-white">{shorten(connected.address)}</span>
      <span class="text-xs text-gray-500 hidden md:inline">via WalletConnect</span>
    </div>

    <button 
      class="text-xs text-gray-500 hover:text-red-400 transition-colors" 
      onclick={disconnect}
    >
      Disconnect
    </button>
  {:else}
    <button 
      class="bg-purple-600 hover:bg-purple-700 text-white text-sm font-medium py-1.5 px-4 rounded-lg transition-colors shadow-lg shadow-purple-900/20"
      onclick={connect}
      disabled={connecting}
    >
      {connecting ? "Connecting..." : "Connect Wallet"}
    </button>
  {/if}

  {#if error}
    <div class="absolute right-0 top-full mt-2 bg-red-900/90 border border-red-700 text-red-200 text-xs px-3 py-2 rounded-md z-50 whitespace-nowrap">
      {error}
    </div>
  {/if}
</div>