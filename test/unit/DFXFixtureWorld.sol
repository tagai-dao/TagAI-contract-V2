// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

/// Test-only DF singleton, encoded independently of the factory.
contract DFXFixtureWorld {
    bytes private record;

    function configure(address pool, address token, address factory, address community) external {
        record = abi.encodePacked(pool, token, factory, community, address(0x1234), uint16(2000));
    }

    function setRaw(bytes calldata data) external {
        record = data;
    }

    function getRecord(bytes32 id, bytes32[] calldata keys) external view returns (bytes memory, bytes32, bytes memory) {
        require(id == bytes32(abi.encodePacked(bytes2("tb"), bytes14("df"), bytes16("DFXStarConfig"))), "Wrong table");
        require(keys.length == 0, "Expected singleton");
        return (record, bytes32(0), bytes(""));
    }
}
