// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import {Script, console2} from "forge-std/Script.sol";
import {DFXStarScoreStakingFactory} from "../src/nutbox/dapps/dfxstar-score-staking/DFXStarScoreStakingFactory.sol";

/// Deploy only the factory and its template. Committee approval and World binding are separate operations.
contract DeployBSCDFXStarFactoryV3 is Script {
    address internal constant COMMUNITY_FACTORY = 0x5597e814399906095ecaA5769A40394F58E5E0Cf;

    function run() external returns (DFXStarScoreStakingFactory factory) {
        require(block.chainid == 56 && COMMUNITY_FACTORY.code.length != 0, "BSC CommunityFactory required");
        vm.startBroadcast();
        factory = new DFXStarScoreStakingFactory(COMMUNITY_FACTORY);
        vm.stopBroadcast();
        address template = factory.poolTemplate();
        require(template.code.length > 0 && template.code.length <= 24576, "Invalid pool template");
        require(address(factory).code.length <= 24576, "Invalid factory size");
        console2.log("DF_STAKE_FACTORY", address(factory));
        console2.log("Pool template", template);
    }
}
