# DFXStar 新赛季接入

开发状态为待审核，未部署。对应 Dark Forest 的 `c01a80a`（矿池 V2）和 `2c752ab`（工厂 V3）。两个版本号表示接口能力，与 TagAI 的发布版本号分别管理。V19.3 的已部署地址和历史记录继续保留。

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

## 上线顺序

1. 经审核后使用 `script/DeployBSCDFXStarFactoryV3.s.sol` 部署新工厂和模板，使用指定的签名账号。旧版部署脚本只用于查阅历史，不用于本次发布。
2. 核对新地址及版本，由 Committee 批准新工厂。在 DF 的新赛季配置中指定同一工厂、社区和代币。
3. 部署新 World，先写入空池配置。由社区管理员核对现有矿池顺序、比例和费用，使用 DF 的 AddAIPRODFXStarPool 脚本建池。
4. World 管理员调用 `df__bindScorePool` 后再开局。现有矿池没有自动迁移，也不需要对旧赛季清仓。

## 本地验证

使用仓库锁定的 Solidity 0.8.26、OpenZeppelin 4.9.6 和 Foundry，初始化子模块后运行 `forge test --match-contract DFXStarScoreStakingTest`。默认配置指向本地 RPC，测试时使用单独的本地节点。

本地初始化分两步执行。`Init.run()` 先创建社区，在 initialized.json 中把积分池记为空地址。配置本地 World 后再调用同一脚本的 `addScorePool(address)`，参数为该 World。此示例只支持 31337、零建池费、仅有一个 SocialCuration 池的测试社区。
