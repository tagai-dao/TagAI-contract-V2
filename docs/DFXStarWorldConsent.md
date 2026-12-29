# DFXStar 新赛季接入

工厂 V3 和矿池模板 V2 已于 2026-12-29 部署至 BSC 并通过 BscScan 源码验证，待 Committee 多签授权。对应 Dark Forest 的 `c01a80a`（矿池 V2）和 `2c752ab`（工厂 V3）。两个版本号表示接口能力，与 TagAI 的发布版本号分别管理。V19.3 的已部署地址和历史记录继续保留。

## 积分生命周期

- 工厂的 `stakeLifecycleVersion()` 返回 3，矿池模板和克隆返回 2。
- 只有建池时绑定的 World 可以调用 `depositFromGame` 和 `clearStakeFromGame`。工厂的管理员名单不授予记分权限。
- 清除前先按旧权重结算社区奖励和注入奖励，再将该玩家的质押和两种奖励债务归零，扣减池总量。未领取的奖励继续归玩家，重复清除空仓位无操作。重新质押时按当前累计值建立奖励债务，中间空档不计收益。
- 保留 TagAI V19.3 的原生币退款行为。DF 的 Solidity 依赖版本不同，两个项目按接口和实际结算行为验证兼容性，不要求字节码相同。

## World 授权

工厂保留 `createPool(community, name, abi.encode(world))`。工厂直接向 World 的 MUD Store 请求 `getRecord(bytes32,bytes32[])`，键数组为空，表为命名空间 df 下的 DFXStarConfig。表标识由 2 字节 tb、14 字节 df 和 16 字节 DFXStarConfig 拼接，各段右侧补零。

静态记录必须是 102 字节，使用紧凑编码：

| 偏移 | 长度 | 字段 |
| --- | --- | --- |
| 0 | 20 | 矿池，创建前必须为空 |
| 20 | 20 | 支付代币，必须有代码且匹配社区代币 |
| 40 | 20 | 授权工厂，必须是当前工厂 |
| 60 | 20 | 授权社区，必须是调用建池的注册社区 |
| 80 | 20 | 购银系统 |
| 100 | 2 | 销毁比例，以万分比表示 |

工厂只在授权校验通过后创建克隆并记录 `poolOfWorld`。World 的配置写入权限应由游戏侧保护。配置结构变更时，两端必须一起复核。

## BSC 主网部署

- [工厂 V3](https://bscscan.com/address/0xca4F83fC1964545c3e8D658F5fa213e6428c0feE#code) `0xca4F83fC1964545c3e8D658F5fa213e6428c0feE`
- [矿池模板 V2](https://bscscan.com/address/0x3cC5d28812D3f34d491789C0D26cc86fCFeE9EA8#code) `0x3cC5d28812D3f34d491789C0D26cc86fCFeE9EA8`
- [部署交易](https://bscscan.com/tx/0x0ba0f2673f254a71b39f113995c8fad2d644ac5f534ac66696832529e2ff6108) 位于区块 `142149715`，实际消耗 2,112,344 Gas，费用 0.0001056172 BNB。
- 部署账户与工厂所有者均为 `0x78C2aF38330C5b41Ae7946A313e43cDCEEaf8611`。构造参数是原 CommunityFactory `0x5597e814399906095ecaA5769A40394F58E5E0Cf`。工厂构造函数同时部署模板。
- 合约源码提交为 `22d5336319c42c93b3dd8246f81449a51975e937`。使用 bsc_mainnet 配置和 Solidity 0.8.26，启用 viaIR，优化器运行 100 次，目标 Cancun。用[标准编译输入](../deployments/56/dfxstar-factory-v3.standard-json.json)复编，核对创建代码、链上运行时代码和浏览器返回的 40 个源文件。
- [部署记录](../deployments/56/dfxstar-factory-v3.json)包含交易、区块、代码摘要和白名单快照。

## Committee 多签

在 BSC 网络使用 Safe `0x871fb7006C5964B21695Ba20006021777A26146C`（2/3），导入 [Transaction Builder 文件](../deployments/56/dfxstar-factory-v3.safe.json)。[文件 SHA-256](../deployments/56/dfxstar-factory-v3.safe.json.sha256) 和[分叉模拟](../deployments/56/dfxstar-factory-v3-simulation.json)单独存放。

仅执行一笔普通调用，目标 Committee `0xe10F967DD356504EDB731612789D0D0f0ba2929f`，金额 0 BNB。参数为工厂地址。

```solidity
adminAddContract(0xca4F83fC1964545c3e8D658F5fa213e6428c0feE)
```

区块 142150318 的核验结果为新工厂尚未获准，V19.3 工厂已获准。分叉上模拟从 Safe 地址调用后，新工厂许可变为 true，旧工厂许可保留，随后恢复快照。模拟没有进行真实签名或提案。

## 后续顺序

1. 多签执行后复查 `Committee.verifyContract` 对新工厂返回 true，保留旧工厂许可。
2. 新 World 使用上述工厂地址，部署时保留空池配置。不要重复执行工厂部署脚本。
3. AIPRO 社区管理员核对当前池子、比例和费用后单独建池，World 管理员核对绑定关系并调用 `df__bindScorePool`。
4. 验收完成再开局。本次只部署了工厂和模板，未创建矿池或新 World，也没有迁移历史池。

## 本地验证

使用仓库锁定的 Solidity 0.8.26、OpenZeppelin 4.9.6 和 Foundry，初始化子模块后运行 `forge test --match-contract DFXStarScoreStakingTest`。默认配置指向本地 RPC，测试时使用单独的本地节点。

本地初始化分两步执行。`Init.run()` 先创建社区，在 initialized.json 中把积分池记为空地址。配置本地 World 后再调用同一脚本的 `addScorePool(address)`，参数为该 World。此示例只支持 31337、零建池费、仅有一个 SocialCuration 池的测试社区。
