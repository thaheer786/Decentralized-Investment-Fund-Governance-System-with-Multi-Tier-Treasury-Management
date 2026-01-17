// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Types} from "../interfaces/Types.sol";
import {DAOAccessControl} from "../access/DAOAccessControl.sol";
import {ITreasury} from "../interfaces/ITreasury.sol";

/// @title Treasury
/// @notice Multi-tier treasury for CryptoVentures DAO supporting category budgets and safe transfers
/// @dev Implements ITreasury and exposes category controls; only Governance may transfer funds
contract Treasury is ReentrancyGuard, ITreasury {
    DAOAccessControl public access;
    address public governance;

    mapping(Types.Category => uint256) private _categoryLimit;
    mapping(Types.Category => uint256) private _categoryBudget;

    modifier onlyGovernance() {
        require(msg.sender == governance, "Only governance");
        _;
    }

    modifier onlyTreasuryAdmin() {
        require(
            access.hasRole(access.TREASURER_ROLE(), msg.sender) || access.hasRole(access.GUARDIAN_ROLE(), msg.sender),
            "Not treasurer/guardian"
        );
        _;
    }

    constructor(DAOAccessControl _access, address _governance) {
        access = _access;
        governance = _governance;
    }

    /// @notice Deposit ETH into the treasury
    function deposit() external payable {
        emit TreasuryDeposited(msg.sender, msg.value);
    }

    /// @notice Transfer funds (only governance) from a category budget
    /// @param to Recipient payable address
    /// @param amount Amount of ETH to transfer
    /// @param category Treasury category to debit
    function transfer(address payable to, uint256 amount, Types.Category category) external onlyGovernance nonReentrant {
        uint256 budget = _categoryBudget[category];
        require(budget >= amount, "Insufficient category budget");
        _categoryBudget[category] = budget - amount;
        (bool ok, ) = to.call{value: amount}("");
        require(ok, "ETH transfer failed");
        emit TreasuryTransfer(to, amount, category);
    }

    /// @notice Set category limit (treasurer/guardian only)
    /// @param category Category to update
    /// @param limit New cap for the category budget
    function setCategoryLimit(Types.Category category, uint256 limit) external onlyTreasuryAdmin {
        _categoryLimit[category] = limit;
        emit CategoryLimitSet(category, limit);
    }

    /// @notice Set category budget (treasurer/guardian only)
    /// @param category Category to update
    /// @param budget New available budget amount
    function setCategoryBudget(Types.Category category, uint256 budget) external onlyTreasuryAdmin {
        require(budget <= _categoryLimit[category], "Budget exceeds limit");
        require(budget <= address(this).balance, "Budget exceeds treasury balance");
        _categoryBudget[category] = budget;
        emit CategoryBudgetSet(category, budget);
    }

    /// @notice Read category info
    /// @param category Category to read
    /// @return budget Current budget available
    /// @return limit Current limit cap
    function getCategoryInfo(Types.Category category) external view returns (uint256 budget, uint256 limit) {
        return (_categoryBudget[category], _categoryLimit[category]);
    }

    /// @notice Read total ETH in treasury
    function getTotalBalance() external view returns (uint256) {
        return address(this).balance;
    }

    /// @notice Update the governance address allowed to execute transfers (guardian only)
    /// @param _gov The new governance contract address
    function updateGovernance(address _gov) external {
        require(access.hasRole(access.GUARDIAN_ROLE(), msg.sender), "Not guardian");
        require(_gov != address(0), "Invalid governance");
        governance = _gov;
    }

    receive() external payable {}
}
