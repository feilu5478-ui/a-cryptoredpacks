import { HardhatRuntimeEnvironment } from "hardhat/types";
import { Wallet } from "ethers"; // 添加 Wallet 类型用于处理私钥

export default async function (hre: HardhatRuntimeEnvironment) {
  const { deploy, log } = hre.deployments;

  // 1. 处理环境变量
  const privateKey = process.env.PRIVATE_KEY;
  if (!privateKey || privateKey === "") {
    throw new Error("❌ 请在 .env 文件中设置 PRIVATE_KEY");
  }

  // 2. 创建部署者钱包
  let deployer: Wallet;
  try {
    deployer = new Wallet(privateKey, hre.ethers.provider);
  } catch {
    throw new Error(`❌ 创建部署者钱包失败`);
  }
  log(`🔑 部署者地址: ${deployer.address}`);

  try {
    log("🚀 开始部署 CryptoRedPacks 合约...");
    const certificate = await deploy("CryptoRedPacks", {
      from: deployer.address,
      args: [100, 0], // 手续费率与最小过期时间参数
      log: true,
    });
    log(`✅ CryptoRedPacks 已部署! 地址: ${certificate.address}`);
    // 6. 记录部署信息
    log("\n📝 部署摘要:");
    log(`- 网络: ${hre.network.name} (Chain ID: ${hre.network.config.chainId})`);
    log(`- 部署者: ${deployer.address}`);
    log(`- CryptoRedPacks: ${certificate.address}`);
  } catch (error) {
    log(`❌ 部署失败: ${(error as Error).message}`);
    throw error; // 抛出错误使部署终止
  }

  // 部署后提示
  log("🎉 部署完成! 使用以下命令进行验证:");
  log(`> npx hardhat verify --network ${hre.network.name} DEPLOYED_ADDRESS PARAMETERS`);
}
