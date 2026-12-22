// SPDX-License-Identifier: MIT

pragma solidity ^0.8.20;

import "../../interfaces/IPoolFactory.sol";
import "./DFXStarScoreStaking.sol";
import "@openzeppelin/contracts/proxy/Clones.sol";
import "../../CommunityFactory.sol";
import "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @dev MUD IStoreRead, with ResourceId and EncodedLengths unwrapped for ABI compatibility.
interface IDFXWorldStore {
    function getRecord(bytes32 tableId, bytes32[] calldata keys)
        external view returns (bytes memory staticData, bytes32 encodedLengths, bytes memory dynamicData);
}

/**
 * @title DFXStarScoreStakingFactory
 * @dev Score staking pool factory. Each pool is bound to one game World at create time.
 *
 * createPool meta must be abi.encode(world). That World alone may call depositFromGame.
 * One World can only bind one pool (poolOfWorld).
 *
 * isAdmin on this factory is kept for owner bookkeeping; it no longer gates deposits.
 */
contract DFXStarScoreStakingFactory is IPoolFactory, Ownable2Step {
    uint256 public constant stakeLifecycleVersion = 3;
    // WorldResourceIdLib.encode(RESOURCE_TABLE, "df", "DFXStarConfig")
    bytes32 private constant CONFIG_TABLE = 0x7462646600000000000000000000000044465853746172436f6e666967000000;
    address public immutable communityFactory;
    address public immutable poolTemplate;

    /// @dev Kept for compatibility; depositFromGame no longer checks this list.
    mapping(address => bool) public isAdmin;

    /// @dev One World can only have one score pool.
    mapping(address => address) public poolOfWorld;

    event AdminAdded(address indexed admin);
    event AdminRemoved(address indexed admin);
    event DFXStarScoreStakingCreated(address indexed pool, address indexed community, string name);
    event WorldBound(address indexed world, address indexed pool);

    constructor(address _communityFactory) {
        require(_communityFactory != address(0), "Invalid address");
        communityFactory = _communityFactory;
        poolTemplate = address(new DFXStarScoreStaking());
    }

    function addAdmin(address _admin) external onlyOwner {
        require(_admin != address(0), "Invalid address");
        require(!isAdmin[_admin], "Already admin");
        isAdmin[_admin] = true;
        emit AdminAdded(_admin);
    }

    function removeAdmin(address _admin) external onlyOwner {
        require(isAdmin[_admin], "Not admin");
        isAdmin[_admin] = false;
        emit AdminRemoved(_admin);
    }

    /**
     * @notice Create a pool bound to one World.
     * @param community Community address (must be msg.sender)
     * @param name Pool name
     * @param meta abi.encode(world); length must be 32
     */
    function createPool(address community, string memory name, bytes calldata meta) external override returns (address) {
        require(community == msg.sender, "Permission denied: caller is not community");
        require(CommunityFactory(payable(communityFactory)).createdCommunity(community), "Invalid community");
        require(meta.length == 32, "World meta");
        address world = abi.decode(meta, (address));
        require(world != address(0), "Invalid world");
        address existing = poolOfWorld[world];
        require(existing == address(0), "World already bound");
        _requireWorldConsent(world, community);

        address clone = Clones.clone(poolTemplate);
        DFXStarScoreStaking pool = DFXStarScoreStaking(payable(clone));
        pool.initialize(community, world);
        poolOfWorld[world] = address(pool);

        emit DFXStarScoreStakingCreated(address(pool), community, name);
        emit WorldBound(world, address(pool));
        return address(pool);
    }

    /// @dev Read the World's own singleton. Never take binding parameters from the creator.
    function _requireWorldConsent(address world, address community) private view {
        require(world.code.length != 0, "World has no code");
        (bytes memory data,,) = IDFXWorldStore(world).getRecord(CONFIG_TABLE, new bytes32[](0));
        // DF packs five addresses and uint16 burnBps. Only the first four addresses authorize creation.
        require(data.length == 102, "Invalid World config");
        address pool;
        address token;
        address factory;
        address approved;
        assembly ("memory-safe") {
            let start := add(data, 32)
            pool := shr(96, mload(start))
            token := shr(96, mload(add(start, 20)))
            factory := shr(96, mload(add(start, 40)))
            approved := shr(96, mload(add(start, 60)))
        }
        require(pool == address(0) && factory == address(this) && approved == community, "World consent missing");
        require(token.code.length != 0 && Community(payable(community)).getCommunityToken() == token, "World token mismatch");
    }
}
