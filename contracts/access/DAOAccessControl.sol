// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

/// @title DAOAccessControl
/// @notice Centralized role management and emergency pause for CryptoVentures DAO
/// @dev Deploy this contract and set it as the admin for Governance and Treasury
/// @title DAOAccessControl
/// @notice Centralized role management and emergency pause for CryptoVentures DAO
/// @dev Deploy this contract and set it as the admin for Governance and Treasury
contract DAOAccessControl is AccessControl, Pausable {
    /// @notice Role for creating and starting proposals
    bytes32 public constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    /// @notice Role for voting and general participation (informational)
    bytes32 public constant VOTER_ROLE = keccak256("VOTER_ROLE");
    /// @notice Role for executing queued proposals
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    /// @notice Role for treasury management (limits/budgets)
    bytes32 public constant TREASURER_ROLE = keccak256("TREASURER_ROLE");
    /// @notice Guardian role for emergency actions and pause
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    /// @notice Deploy with an initial admin who receives DEFAULT_ADMIN_ROLE and GUARDIAN_ROLE
    /// @param admin The initial admin address
    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(GUARDIAN_ROLE, admin);
    }

    /// @notice Pause all sensitive actions (guardian only)
    function pause() external onlyRole(GUARDIAN_ROLE) {
        _pause();
    }

    /// @notice Unpause the system (guardian only)
    function unpause() external onlyRole(GUARDIAN_ROLE) {
        _unpause();
    }
}
