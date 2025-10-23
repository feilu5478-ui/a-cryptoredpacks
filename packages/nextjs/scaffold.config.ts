import * as chains from "viem/chains";
// import { Chain } from "viem";

export type BaseConfig = {
  targetNetworks: readonly chains.Chain[];
  pollingInterval: number;
  alchemyApiKey: string;
  rpcOverrides?: Record<number, string>;
  walletConnectProjectId: string;
  onlyLocalBurnerWallet: boolean;
};

// 1. 添加自定义的本地 Geth 链定义
const localGethChain: chains.Chain = {
  id: 1337, // 必须与 Geth 启动的 chainId 一致
  name: "Local Geth私链",
  // network: "localgeth",
  nativeCurrency: {
    name: "Ether",
    symbol: "ETH",
    decimals: 18,
  },
  rpcUrls: {
    default: {
      http: ["http://localhost:8888"],
    },
    public: {
      http: ["http://localhost:8888"],
    },
  },
  testnet: true, // 标记为测试网
};

// 2. 定义合约配置类型
type ContractConfig = {
  name: string;
  address?: string; // 可选，部署后填入
  abi?: any[]; // 可自动生成
};

export type ScaffoldConfig = {
  targetNetworks: readonly chains.Chain[];
  pollingInterval: number;
  alchemyApiKey: string;
  rpcOverrides?: Record<number, string>;
  walletConnectProjectId: string;
  onlyLocalBurnerWallet: boolean;
  contracts?: ContractConfig[]; // 新增合约配置项
};
// export type ScaffoldConfig = BaseConfig;

export const DEFAULT_ALCHEMY_API_KEY = "oKxs-03sij-U_N0iOlrSsZFr29-IqbuF";

const scaffoldConfig = {
  // The networks on which your DApp is live
  // targetNetworks: [chains.hardhat],
  // 使用您自定义的本地 Geth 链
  targetNetworks: [localGethChain],
  // The interval at which your front-end polls the RPC servers for new data (it has no effect if you only target the local network (default is 4000))
  // pollingInterval: 30000,
  // 较短的轮询间隔更适合本地开发
  pollingInterval: 1000, // 1 秒
  // This is ours Alchemy's default API key.
  // You can get your own at https://dashboard.alchemyapi.io
  // It's recommended to store it in an env variable:
  // .env.local for local testing, and in the Vercel/system env config for live apps.
  alchemyApiKey: process.env.NEXT_PUBLIC_ALCHEMY_API_KEY || DEFAULT_ALCHEMY_API_KEY,
  // If you want to use a different RPC for a specific network, you can add it here.
  // The key is the chain ID, and the value is the HTTP RPC URL
  // rpcOverrides: {
  //   // Example:
  //   // [chains.mainnet.id]: "https://mainnet.rpc.buidlguidl.com",
  // },
  // RPC 覆盖 - 专门为本地 Geth 配置
  rpcOverrides: {
    1337: "http://localhost:8888", // 指定 chainId 1337 的 RPC
  },
  // This is ours WalletConnect's default project ID.
  // You can get your own at https://cloud.walletconnect.com
  // It's recommended to store it in an env variable:
  // .env.local for local testing, and in the Vercel/system env config for live apps.
  walletConnectProjectId: process.env.NEXT_PUBLIC_WALLET_CONNECT_PROJECT_ID || "3a8170812b534d0ff9d794f19a901d64",
  onlyLocalBurnerWallet: true,
  // 新增合约配置（部署后填入实际地址）
  contracts: [
    {
      name: "CryptoRedPacks",
      address: "0xE2F5afAbBF657ED4CC66B0C359d4158E3dC91959",
      // 部署后填入地址: 0x...
    },
  ],
} as const satisfies ScaffoldConfig;
// 4. 导出合约地址的单独引用（便于使用）
export const CryptoRedPacks = "0xE2F5afAbBF657ED4CC66B0C359d4158E3dC91959"; // 部署后替换

export default scaffoldConfig;
