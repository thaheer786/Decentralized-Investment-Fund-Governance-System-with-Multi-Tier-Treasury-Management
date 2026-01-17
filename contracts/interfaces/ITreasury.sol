// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Types} from "./Types.sol";

/// @title ITreasury interface for CryptoVentures DAO
/// @notice Interface to interact with the multi-tier treasury
interface ITreasury {
    /// @notice Emitted when ETH is deposited into the treasury
    event TreasuryDeposited(address indexed from, uint256 amount);

    /// @notice Emitted when funds are transferred from a category
    event TreasuryTransfer(address indexed to, uint256 amount, Types.Category indexed category);

    /// @notice Emitted when category limits are updated
    event CategoryLimitSet(Types.Category indexed category, uint256 limit);

    /// @notice Emitted when category budgets are updated
    event CategoryBudgetSet(Types.Category indexed category, uint256 budget);

    /// @notice Deposit ETH into the treasury
    function deposit() external payable;

    /// @notice Transfer funds for an executed proposal (only governance)
    function transfer(address payable to, uint256 amount, Types.Category category) external;

    /// @notice Set the budget cap for a category (guardian/treasurer only)
    function setCategoryLimit(Types.Category category, uint256 limit) external;

    /// @notice Set the current budget available for a category (guardian/treasurer only)
    function setCategoryBudget(Types.Category category, uint256 budget) external;

    /// @notice Read category budget and limit
    function getCategoryInfo(Types.Category category) external view returns (uint256 budget, uint256 limit);

    /// @notice Read total ETH in treasury
    function getTotalBalance() external view returns (uint256);
}
