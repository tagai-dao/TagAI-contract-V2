// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import "forge-std/Script.sol";
import "../src/pump/IPShare.sol";
import "../src/interfaces/ICommunity.sol";

interface ILocalScoreFactory {
    function stakeLifecycleVersion() external view returns (uint256);
    function poolOfWorld(address world) external view returns (address);
}

/**
 * @title Init
 * @notice Local initialization script - run after Deploy.s.sol
 * @dev Run:
 *   PRIVATE_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80 \
 *   forge script script/Init.s.sol:Init --rpc-url http://localhost:8545 --broadcast
 *
 * run() creates a local token and community. Configure that community, token and
 * factory in DF before calling addScorePool(address) with the World address.
 */
contract Init is Script {
    // Config
    string constant TICK = "TEST";
    bytes32 constant SALT = bytes32(uint256(1));

    function run() external {
        require(block.chainid == 31337, "Local only");
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        // Read deployed addresses
        string memory addressesJson = _readAddresses();
        address pumpAddr = vm.parseJsonAddress(addressesJson, ".Pump");
        address ipshareAddr = vm.parseJsonAddress(addressesJson, ".IPShare");
        address calculatorAddr = vm.parseJsonAddress(addressesJson, ".HourlyTickCalculator");

        address dfxFactoryAddr = vm.parseJsonAddress(addressesJson, ".DFXStarScoreStakingFactory");

        IPShare ipshare = IPShare(payable(ipshareAddr));

        vm.startBroadcast(deployerPrivateKey);

        // ─── Step 2: Create test token via Pump (creates Community + SocialCuration) ───
        // Pump.createToken requires:
        // - IPShare created for msg.sender (or pays createFee)
        // - Nutbox fees (0 in local)
        // - Pump createFee (0.005 ETH default)

        // Ensure IPShare is created for deployer (free in local since createFee=0)
        if (!ipshare.ipshareCreated(deployer)) {
            ipshare.createShare(deployer);
            console.log("IPShare created for deployer");
        }

        // Create token via Pump.createToken
        // Fee breakdown: createFee(0.005) + ipshareCreateFee(0) + nutboxFees(0) = 0.005 ETH
        address token = _createToken(pumpAddr, TICK, SALT, 0.005 ether);
        console.log("Token:", token);

        // Get Community address from Token (Token.nutboxCommunity is public)
        address community;
        {
            (bool success, bytes memory data) = token.staticcall(abi.encodeWithSignature("nutboxCommunity()"));
            require(success, "Failed to get nutboxCommunity");
            community = abi.decode(data, (address));
        }
        console.log("Community:", community);

        // Get SocialCuration pool
        address socialPool;
        {
            (bool success, bytes memory data) = token.staticcall(abi.encodeWithSignature("nutboxSocialPool()"));
            require(success, "Failed to get nutboxSocialPool");
            socialPool = abi.decode(data, (address));
        }
        console.log("SocialCuration Pool:", socialPool);

        // The community address is only known now. Wait for World consent.
        address dfxPool = address(0);
        vm.stopBroadcast();

        // ─── Write initialized addresses ───
        _writeInitialized(dfxFactoryAddr, token, community, socialPool, dfxPool, calculatorAddr, deployer);

        console.log("");
        console.log("=== Initialization Summary ===");
        console.log("DFXStarScoreStakingFactory:", dfxFactoryAddr);
        console.log("Token:", token);
        console.log("Community:", community);
        console.log("SocialCuration Pool:", socialPool);
        console.log("Configure DF first, then call addScorePool(world).");
        console.log("HourlyTickCalculator:", calculatorAddr);
    }

    function _createToken(address pump, string memory tick, bytes32 salt, uint256 value) internal returns (address) {
        (bool success, bytes memory data) =
            pump.call{value: value}(abi.encodeWithSignature("createToken(string,bytes32)", tick, salt));
        require(success, "createToken failed");
        return abi.decode(data, (address));
    }

    function addScorePool(address world) external returns (address pool) {
        require(block.chainid == 31337 && world.code.length != 0, "Local World required");
        string memory json = vm.readFile("deployments/31337/initialized.json");
        address community = vm.parseJsonAddress(json, ".Community");
        address factory = vm.parseJsonAddress(json, ".DFXStarScoreStakingFactory");
        require(vm.parseJsonAddress(json, ".DFXStarScoreStakingPool") == address(0), "Pool already recorded");
        require(ILocalScoreFactory(factory).stakeLifecycleVersion() == 3, "Factory v3 required");

        // Local fixture has exactly one existing SocialCuration pool.
        uint16[] memory ratios = new uint16[](2);
        ratios[1] = 10000;
        vm.startBroadcast(vm.envUint("PRIVATE_KEY"));
        ICommunity(community).adminAddPool("DFXStar Score Staking", ratios, factory, abi.encode(world));
        vm.stopBroadcast();

        pool = ILocalScoreFactory(factory).poolOfWorld(world);
        require(pool.code.length != 0, "Missing score pool");
        _writeInitialized(
            factory, vm.parseJsonAddress(json, ".Token"), community, vm.parseJsonAddress(json, ".SocialCurationPool"),
            pool, vm.parseJsonAddress(json, ".HourlyTickCalculator"), vm.parseJsonAddress(json, ".deployer")
        );
        console.log("World owner must now bind score pool:", pool);
    }

    function _readAddresses() internal view returns (string memory) {
        string memory chainIdStr = vm.toString(block.chainid);
        string memory path = string.concat("deployments/", chainIdStr, "/addresses.json");
        return vm.readFile(path);
    }

    function _writeInitialized(
        address dfxFactory,
        address token,
        address community,
        address socialPool,
        address dfxPool,
        address calculator,
        address deployer
    ) internal {
        string memory chainIdStr = vm.toString(block.chainid);
        string memory dir = string.concat("deployments/", chainIdStr);
        string memory path = string.concat(dir, "/initialized.json");

        string memory json = string.concat(
            "{\n",
            '  "chainId": ',
            chainIdStr,
            ",\n",
            '  "deployer": "',
            vm.toString(deployer),
            '",\n',
            '  "DFXStarScoreStakingFactory": "',
            vm.toString(dfxFactory),
            '",\n',
            '  "Token": "',
            vm.toString(token),
            '",\n',
            '  "Community": "',
            vm.toString(community),
            '",\n',
            '  "SocialCurationPool": "',
            vm.toString(socialPool),
            '",\n',
            '  "DFXStarScoreStakingPool": "',
            vm.toString(dfxPool),
            '",\n',
            '  "HourlyTickCalculator": "',
            vm.toString(calculator),
            '"\n',
            "}\n"
        );

        try vm.createDir(dir, true) {} catch {}
        vm.writeFile(path, json);
        console.log("Initialized addresses written to:", path);
    }
}
