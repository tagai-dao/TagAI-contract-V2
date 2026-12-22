// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

import "forge-std/Test.sol";
import {DFXFixtureWorld} from "./DFXFixtureWorld.sol";
import "../../src/nutbox/Committee.sol";
import "../../src/nutbox/CommunityFactory.sol";
import "../../src/nutbox/Community.sol";
import "../../src/nutbox/calculators/HourlyTickCalculator.sol";
import "../../src/nutbox/dapps/dfxstar-score-staking/DFXStarScoreStaking.sol";
import "../../src/nutbox/dapps/dfxstar-score-staking/DFXStarScoreStakingFactory.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @dev Simple ERC20 for testing (non-mintable, pre-minted supply).
contract TestERC20 is ERC20 {
    constructor(string memory name_, string memory symbol_, uint256 supply) ERC20(name_, symbol_) {
        _mint(msg.sender, supply);
    }
}

/**
 * @title DFXStarScoreStakingTest
 * @notice Unit tests for World-bound DFXStarScoreStaking.
 */
contract DFXStarScoreStakingTest is Test {
    Committee public committee;
    CommunityFactory public communityFactory;
    HourlyTickCalculator public calculator;
    DFXStarScoreStakingFactory public factory;
    TestERC20 public token;
    Community public community;
    DFXStarScoreStaking public pool;

    address public feeRecipient;
    address public world;
    address public world2;
    address public user1;
    address public user2;
    address public injector;

    uint256 private rewardStart;
    uint256 constant TOTAL_SUPPLY = 1_000_000_000 ether;

    function setUp() public {
        feeRecipient = makeAddr("feeRecipient");
        world = address(new DFXFixtureWorld());
        world2 = address(new DFXFixtureWorld());
        user1 = makeAddr("user1");
        user2 = makeAddr("user2");
        injector = makeAddr("injector");

        committee = new Committee(payable(feeRecipient));
        committee.adminSetCreateCommunityFee(0);
        committee.adminSetCommunitySettingsFee(0);
        committee.adminSetPoolOperationFee(0);

        communityFactory = new CommunityFactory(address(committee));
        calculator = new HourlyTickCalculator(address(communityFactory));
        factory = new DFXStarScoreStakingFactory(address(communityFactory));

        committee.adminAddContract(address(calculator));
        committee.adminAddContract(address(factory));

        token = new TestERC20("TestToken", "TT", TOTAL_SUPPLY);

        address communityAddr = communityFactory.createCommunity(
            false, address(token), address(0), bytes(""), address(calculator), bytes("")
        );
        community = Community(payable(communityAddr));

        DFXFixtureWorld(world).configure(address(0), address(token), address(factory), communityAddr);
        DFXFixtureWorld(world2).configure(address(0), address(token), address(factory), communityAddr);

        // meta = abi.encode(world); one World per pool
        uint16[] memory ratios = new uint16[](1);
        ratios[0] = 10_000;
        community.adminAddPool("DFXStar Score Staking", ratios, address(factory), abi.encode(world));

        pool = DFXStarScoreStaking(payable(community.activedPools(0)));

        vm.deal(user1, 10 ether);
        vm.deal(user2, 10 ether);
        vm.deal(injector, 10 ether);
        vm.deal(world, 10 ether);

        token.transfer(injector, 1_000_000 ether);
    }

    // ============ depositFromGame Tests ============

    function test_depositFromGame_success() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        assertEq(pool.getUserStakedAmount(user1), 1000);
        assertEq(pool.getTotalStakedAmount(), 1000);
        assertEq(pool.world(), world);
        assertEq(factory.poolOfWorld(world), address(pool));
    }

    function test_depositFromGame_multipleUsers() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.prank(world);
        pool.depositFromGame{value: 0}(user2, 2000);

        assertEq(pool.getUserStakedAmount(user1), 1000);
        assertEq(pool.getUserStakedAmount(user2), 2000);
        assertEq(pool.getTotalStakedAmount(), 3000);
    }

    function test_depositFromGame_revertNotWorld() public {
        vm.expectRevert("Not world");
        vm.prank(user1);
        pool.depositFromGame{value: 0}(user1, 1000);
    }

    function test_depositFromGame_revertZeroAmount() public {
        vm.expectRevert("Amount=0");
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 0);
    }

    function test_depositFromGame_revertZeroAddress() public {
        vm.expectRevert("Invalid user");
        vm.prank(world);
        pool.depositFromGame{value: 0}(address(0), 1000);
    }

    function test_depositFromGame_accumulate() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 500);

        assertEq(pool.getUserStakedAmount(user1), 1500);
        assertEq(pool.getTotalStakedAmount(), 1500);
    }

    function test_depositFromGame_preservesEarnedCommunityRewardsOnRepeatedTopUp() public {
        _startCommunityRewards();

        vm.warp(rewardStart + 1 hours);
        uint256 earned = pool.getPendingCommunityRewards(user1);
        assertEq(earned, 1000 ether);

        vm.startPrank(world);
        pool.depositFromGame(user1, 1000);
        pool.depositFromGame(user1, 1000);
        vm.stopPrank();
        assertEq(pool.getPendingCommunityRewards(user1), earned);

        vm.prank(user1);
        community.withdrawPoolsRewards(_poolAddresses());
        assertEq(token.balanceOf(user1), earned);
        assertEq(pool.getPendingCommunityRewards(user1), 0);
    }

    function test_depositFromGame_allocatesPastRewardsBeforeNewStake() public {
        _startCommunityRewards();

        vm.warp(rewardStart + 1 hours);
        vm.prank(world);
        pool.depositFromGame(user2, 1000);
        assertEq(pool.getPendingCommunityRewards(user1), 1000 ether);
        assertEq(pool.getPendingCommunityRewards(user2), 0);

        vm.warp(rewardStart + 2 hours);
        assertEq(pool.getPendingCommunityRewards(user1), 1500 ether);
        assertEq(pool.getPendingCommunityRewards(user2), 500 ether);
    }

    function test_depositFromGame_refundsAttachedValueToOrigin() public {
        // World pays msg.value as msg.sender; refund goes to tx.origin (player).
        uint256 worldBalance = world.balance;
        uint256 playerBalance = user1.balance;
        vm.prank(world, user1);
        pool.depositFromGame{value: 0.001 ether}(user1, 1000);

        assertEq(world.balance, worldBalance - 0.001 ether);
        assertEq(user1.balance, playerBalance + 0.001 ether);
        assertEq(pool.getUserStakedAmount(user1), 1000);
        assertEq(address(pool).balance, 0);
    }

    function test_clearStake_onlyWorldAndIdempotent() public {
        assertEq(pool.stakeLifecycleVersion(), 2);
        vm.prank(world);
        pool.depositFromGame(user1, 1000);
        vm.expectRevert("Not world");
        pool.clearStakeFromGame(user1);
        assertEq(pool.getUserStakedAmount(user1), 1000);
        vm.startPrank(world);
        vm.expectEmit(true, false, false, true, address(pool));
        emit DFXStarScoreStaking.StakeCleared(user1, 1000);
        pool.clearStakeFromGame(user1);
        pool.clearStakeFromGame(user1);
        vm.stopPrank();
        assertEq(pool.getTotalStakedAmount(), 0);
        assertEq(pool.getUserStakedAmount(user1), 0);
    }

    function test_clearStake_preservesRewardsAndExcludesGapOnRestake() public {
        _startCommunityRewards();
        vm.warp(rewardStart + 1 hours);
        token.approve(address(pool), 60 ether);
        pool.injectRewards(10 ether);
        vm.prank(world);
        pool.clearStakeFromGame(user1);
        assertEq(pool.getPendingCommunityRewards(user1), 1000 ether);
        assertEq(pool.getPendingExternalRewards(user1), 10 ether);
        assertEq(community.getUserDebt(address(pool), user1), 0);
        vm.prank(world);
        pool.depositFromGame(user2, 1000);
        pool.injectRewards(20 ether);
        vm.warp(rewardStart + 2 hours);
        vm.prank(world);
        pool.depositFromGame(user1, 1000);
        assertEq(pool.getTotalStakedAmount(), 2000);
        assertEq(pool.getPendingCommunityRewards(user1), 1000 ether);
        assertEq(pool.getPendingExternalRewards(user1), 10 ether);
        pool.injectRewards(30 ether);
        vm.warp(rewardStart + 3 hours);
        vm.prank(world);
        pool.clearStakeFromGame(user1);
        assertEq(pool.getTotalStakedAmount(), 1000);
        assertEq(pool.getPendingExternalRewards(user2), 35 ether);
        assertEq(pool.getPendingCommunityRewards(user2), 1500 ether);
        vm.startPrank(user1);
        pool.claimExternalRewards();
        community.withdrawPoolsRewards(_poolAddresses());
        vm.stopPrank();
        assertEq(token.balanceOf(user1), 1525 ether);
        assertEq(pool.getPendingExternalRewards(user1), 0);
        assertEq(pool.getPendingCommunityRewards(user1), 0);
    }

    // ============ createPool meta Tests ============

    function test_factoryAndPoolLifecycleVersions() public view {
        assertEq(factory.stakeLifecycleVersion(), 3);
        assertEq(pool.stakeLifecycleVersion(), 2);
    }

    function _rejectWorld(address candidate, string memory reason) private {
        uint16[] memory ratios = new uint16[](2);
        ratios[0] = 10000;
        vm.expectRevert(bytes(reason));
        community.adminAddPool("Rejected", ratios, address(factory), abi.encode(candidate));
        assertEq(factory.poolOfWorld(candidate), address(0));
    }

    function test_createPool_requiresCompleteWorldRecord() public {
        _rejectWorld(user2, "World has no code");
        DFXFixtureWorld fresh = new DFXFixtureWorld();
        _rejectWorld(address(fresh), "Invalid World config");
        fresh.setRaw(new bytes(101));
        _rejectWorld(address(fresh), "Invalid World config");
        fresh.setRaw(new bytes(103));
        _rejectWorld(address(fresh), "Invalid World config");
    }

    function test_createPool_checksEveryAuthorizationField() public {
        DFXFixtureWorld candidate = DFXFixtureWorld(world2);
        candidate.configure(address(pool), address(token), address(factory), address(community));
        _rejectWorld(world2, "World consent missing");
        candidate.configure(address(0), address(token), address(committee), address(community));
        _rejectWorld(world2, "World consent missing");
        candidate.configure(address(0), address(committee), address(factory), address(community));
        _rejectWorld(world2, "World token mismatch");
        candidate.configure(address(0), user2, address(factory), address(community));
        _rejectWorld(world2, "World token mismatch");
    }

    function test_unapprovedCommunityCannotReserveWorld() public {
        address other = communityFactory.createCommunity(
            false, address(token), address(0), bytes(""), address(calculator), bytes("")
        );
        uint16[] memory ratios = new uint16[](1);
        ratios[0] = 10000;
        vm.expectRevert("World consent missing");
        Community(payable(other)).adminAddPool("Other", ratios, address(factory), abi.encode(world2));
        assertEq(factory.poolOfWorld(world2), address(0));

        ratios = new uint16[](2);
        ratios[0] = 10000;
        community.adminAddPool("Approved", ratios, address(factory), abi.encode(world2));
        assertEq(factory.poolOfWorld(world2), community.activedPools(1));
    }

    function test_createPool_revertEmptyMeta() public {
        uint16[] memory ratios = new uint16[](2);
        ratios[0] = 5000;
        ratios[1] = 5000;
        vm.expectRevert("World meta");
        community.adminAddPool("bad", ratios, address(factory), bytes(""));
    }

    function test_createPool_revertWorldAlreadyBound() public {
        uint16[] memory ratios = new uint16[](2);
        ratios[0] = 5000;
        ratios[1] = 5000;
        vm.expectRevert("World already bound");
        community.adminAddPool("dup", ratios, address(factory), abi.encode(world));
    }

    // ============ injectRewards Tests ============

    function test_injectRewards_success() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        uint256 injectAmount = 10000 ether;
        vm.startPrank(injector);
        token.approve(address(pool), injectAmount);
        pool.injectRewards{value: 0}(injectAmount);
        vm.stopPrank();

        uint256 pending = pool.getPendingExternalRewards(user1);
        assertEq(pending, injectAmount);
    }

    function test_injectRewards_multipleStakers() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.prank(world);
        pool.depositFromGame{value: 0}(user2, 3000);

        uint256 injectAmount = 10000 ether;
        vm.startPrank(injector);
        token.approve(address(pool), injectAmount);
        pool.injectRewards{value: 0}(injectAmount);
        vm.stopPrank();

        uint256 pending1 = pool.getPendingExternalRewards(user1);
        uint256 pending2 = pool.getPendingExternalRewards(user2);

        assertEq(pending1, 2500 ether);
        assertEq(pending2, 7500 ether);
    }

    function test_injectRewards_revertNoStakers() public {
        vm.expectRevert("No stakers");
        vm.prank(injector);
        pool.injectRewards{value: 0}(100 ether);
    }

    function test_injectRewards_revertZeroAmount() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.expectRevert("Amount=0");
        vm.prank(injector);
        pool.injectRewards{value: 0}(0);
    }

    function test_injectRewards_multipleInjections() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.startPrank(injector);
        token.approve(address(pool), type(uint256).max);
        pool.injectRewards{value: 0}(10000 ether);
        pool.injectRewards{value: 0}(5000 ether);
        vm.stopPrank();

        uint256 pending = pool.getPendingExternalRewards(user1);
        assertEq(pending, 15000 ether);
    }

    // ============ claimExternalRewards Tests ============

    function test_claimExternalRewards_success() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        uint256 injectAmount = 10000 ether;
        vm.startPrank(injector);
        token.approve(address(pool), injectAmount);
        pool.injectRewards{value: 0}(injectAmount);
        vm.stopPrank();

        uint256 balanceBefore = token.balanceOf(user1);
        vm.prank(user1);
        pool.claimExternalRewards{value: 0}();
        uint256 balanceAfter = token.balanceOf(user1);

        assertEq(balanceAfter - balanceBefore, injectAmount);
        assertEq(pool.getPendingExternalRewards(user1), 0);
    }

    function test_claimExternalRewards_revertNoRewards() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.expectRevert("No rewards");
        vm.prank(user1);
        pool.claimExternalRewards{value: 0}();
    }

    function test_claimExternalRewards_partialClaim() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.startPrank(injector);
        token.approve(address(pool), type(uint256).max);
        pool.injectRewards{value: 0}(10000 ether);
        vm.stopPrank();

        vm.prank(user1);
        pool.claimExternalRewards{value: 0}();

        vm.startPrank(injector);
        pool.injectRewards{value: 0}(5000 ether);
        vm.stopPrank();

        uint256 balanceBefore = token.balanceOf(user1);
        vm.prank(user1);
        pool.claimExternalRewards{value: 0}();
        uint256 balanceAfter = token.balanceOf(user1);

        assertEq(balanceAfter - balanceBefore, 5000 ether);
    }

    // ============ Multiple Pools Tests ============

    function test_createMultiplePools_differentWorlds() public {
        uint16[] memory ratios = new uint16[](2);
        ratios[0] = 5000;
        ratios[1] = 5000;
        community.adminAddPool("DFXStar Score Staking 2", ratios, address(factory), abi.encode(world2));

        DFXStarScoreStaking pool2 = DFXStarScoreStaking(payable(community.activedPools(1)));
        assertEq(pool2.world(), world2);
        assertEq(factory.poolOfWorld(world2), address(pool2));

        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.prank(world2);
        pool2.depositFromGame{value: 0}(user1, 2000);

        assertEq(pool.getUserStakedAmount(user1), 1000);
        assertEq(pool2.getUserStakedAmount(user1), 2000);
    }

    // ============ Admin Management Tests (bookkeeping only) ============

    function test_addAdmin() public {
        address newAdmin = makeAddr("newAdmin");
        factory.addAdmin(newAdmin);
        assertTrue(factory.isAdmin(newAdmin));
    }

    function test_removeAdmin() public {
        address bookAdmin = makeAddr("bookAdmin");
        factory.addAdmin(bookAdmin);
        factory.removeAdmin(bookAdmin);
        assertFalse(factory.isAdmin(bookAdmin));
    }

    function test_addAdmin_revertNotOwner() public {
        address newAdmin = makeAddr("newAdmin");
        vm.expectRevert("Ownable: caller is not the owner");
        vm.prank(user1);
        factory.addAdmin(newAdmin);
    }

    function test_addAdmin_revertAlreadyAdmin() public {
        address bookAdmin = makeAddr("bookAdmin");
        factory.addAdmin(bookAdmin);
        vm.expectRevert("Already admin");
        factory.addAdmin(bookAdmin);
    }

    function test_removeAdmin_revertNotAdmin() public {
        vm.expectRevert("Not admin");
        factory.removeAdmin(user1);
    }

    // ============ View Functions Tests ============

    function test_getPendingAllRewards() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.startPrank(injector);
        token.approve(address(pool), 10000 ether);
        pool.injectRewards{value: 0}(10000 ether);
        vm.stopPrank();

        (uint256 communityPending, uint256 externalPending) = pool.getPendingAllRewards(user1);
        assertEq(externalPending, 10000 ether);
        assertEq(communityPending, 0);
    }

    function test_getPendingExternalRewards_noStake() public {
        uint256 pending = pool.getPendingExternalRewards(user1);
        assertEq(pending, 0);
    }

    // ============ Edge Cases Tests ============

    function test_depositThenInjectThenDeposit() public {
        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        vm.startPrank(injector);
        token.approve(address(pool), type(uint256).max);
        pool.injectRewards{value: 0}(10000 ether);
        vm.stopPrank();

        vm.prank(world);
        pool.depositFromGame{value: 0}(user2, 1000);

        vm.startPrank(injector);
        pool.injectRewards{value: 0}(10000 ether);
        vm.stopPrank();

        uint256 pending1 = pool.getPendingExternalRewards(user1);
        uint256 pending2 = pool.getPendingExternalRewards(user2);

        assertEq(pending1, 15000 ether);
        assertEq(pending2, 5000 ether);
    }

    function test_noFeeForDeposit() public {
        committee.adminSetPoolOperationFee(0.1 ether);

        vm.prank(world);
        pool.depositFromGame{value: 0}(user1, 1000);

        assertEq(pool.getUserStakedAmount(user1), 1000);
    }

    function _startCommunityRewards() private {
        // Advance to a fresh hour even when the fixture starts at a real fork timestamp.
        rewardStart = (block.timestamp / 1 hours + 1) * 1 hours;
        vm.warp(rewardStart);
        token.approve(address(calculator), 168_000 ether);
        calculator.inject(address(community), 168_000 ether);
        vm.prank(world);
        pool.depositFromGame(user1, 1000);
    }

    function _poolAddresses() private view returns (address[] memory pools) {
        pools = new address[](1);
        pools[0] = address(pool);
    }
}
