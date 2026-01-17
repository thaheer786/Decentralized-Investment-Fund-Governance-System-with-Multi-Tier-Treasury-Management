// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {DAOAccessControl} from "../access/DAOAccessControl.sol";
import {Types} from "../interfaces/Types.sol";
import {ITreasury} from "../interfaces/ITreasury.sol";
import {IGovernance} from "../interfaces/IGovernance.sol";

/// @title Governance
/// @notice Governance system for CryptoVentures DAO with sqrt voting, delegation, timelock, and multi-tier approvals
contract Governance is IGovernance {
    DAOAccessControl public access;
    ITreasury public treasury;

    uint256 public minStakeToPropose; // minimum stake required to create proposals

    // Quorum and approval thresholds (basis points: 1% = 100)
    mapping(Types.ProposalType => uint256) public quorumBps; // of total voting power snapshot
    mapping(Types.ProposalType => uint256) public approvalBps; // of participating votes in favor
    mapping(Types.ProposalType => uint256) public timelockDurations; // seconds

    // Whale dominance cap (basis points of snapshot total voting power)
    mapping(Types.ProposalType => uint256) public maxPowerShareBps; // e.g., 2000 = 20%

    // Operational small expense fast path
    uint256 public operationalSmallThreshold; // amount threshold for small expenses
    uint256 public operationalFastQuorumBps; // smaller quorum for small ops
    uint256 public operationalFastTimelock; // shorter timelock for small ops

    // Stakes and delegation
    mapping(address => uint256) public stakes; // ETH staked by members (deposited to treasury)
    mapping(address => address) public delegateOf; // delegator => delegate
    mapping(address => uint256) public delegatedPowerReceived; // delegate => total stake delegated to them

    // Per-address voting power contribution (sqrt of effective stake)
    mapping(address => uint256) private _currentVotingPower; // cached sqrt(effectiveStake)
    uint256 public globalVotingPowerSum; // sum of all _currentVotingPower

    // Proposals
    uint256 public nextProposalId;
    mapping(uint256 => Types.Proposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVoted; // proposalId => voter => bool

    // Events
    event StakeDeposited(address indexed from, uint256 amount);
    event StakeWithdrawn(address indexed to, uint256 amount);

    constructor(DAOAccessControl _access, ITreasury _treasury) {
        access = _access;
        treasury = _treasury;
        minStakeToPropose = 1 ether;
        // Default governance parameters
        quorumBps[Types.ProposalType.HighConviction] = 2000; // 20%
        quorumBps[Types.ProposalType.Experimental] = 1000; // 10%
        quorumBps[Types.ProposalType.Operational] = 500; // 5%

        approvalBps[Types.ProposalType.HighConviction] = 6000; // 60%
        approvalBps[Types.ProposalType.Experimental] = 5000; // 50%
        approvalBps[Types.ProposalType.Operational] = 5000; // 50%

        timelockDurations[Types.ProposalType.HighConviction] = 2 days;
        timelockDurations[Types.ProposalType.Experimental] = 12 hours;
        timelockDurations[Types.ProposalType.Operational] = 6 hours;

        maxPowerShareBps[Types.ProposalType.HighConviction] = 2000; // 20%
        maxPowerShareBps[Types.ProposalType.Experimental] = 2500; // 25%
        maxPowerShareBps[Types.ProposalType.Operational] = 3000; // 30%

        operationalSmallThreshold = 5 ether;
        operationalFastQuorumBps = 300; // 3%
        operationalFastTimelock = 1 hours;
    }

    // --- Modifiers ---
    modifier onlyProposer() {
        require(access.hasRole(access.PROPOSER_ROLE(), msg.sender), "Not proposer");
        _;
    }

    modifier onlyExecutor() {
        require(access.hasRole(access.EXECUTOR_ROLE(), msg.sender), "Not executor");
        _;
    }

    modifier onlyGuardian() {
        require(access.hasRole(access.GUARDIAN_ROLE(), msg.sender), "Not guardian");
        _;
    }

    modifier notPaused() {
        require(!access.paused(), "System paused");
        _;
    }

    // --- Utilities ---
    function _sqrt(uint256 x) internal pure returns (uint256 y) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
    }

    function _updateVotingPower(address member, uint256 oldEffective, uint256 newEffective) internal {
        uint256 oldPower = _sqrt(oldEffective);
        uint256 newPower = _sqrt(newEffective);
        uint256 cached = _currentVotingPower[member];
        if (cached != oldPower) {
            // bring cache in sync
            cached = oldPower;
            _currentVotingPower[member] = oldPower;
        }
        if (newPower != oldPower) {
            // update global sum
            if (globalVotingPowerSum >= oldPower) {
                globalVotingPowerSum -= oldPower;
            } else {
                globalVotingPowerSum = 0; // should not happen
            }
            globalVotingPowerSum += newPower;
            _currentVotingPower[member] = newPower;
        }
    }

    function _effectiveStake(address member) internal view returns (uint256) {
        return stakes[member] + delegatedPowerReceived[member];
    }

    // --- Staking ---
    /// @notice Deposit ETH into the DAO treasury and gain governance stake
    /// @dev Forwards ETH to the Treasury and updates the caller's stake and voting power cache
    function deposit() external payable notPaused {
        require(msg.value > 0, "No ETH");
        uint256 oldEff = _effectiveStake(msg.sender);
        stakes[msg.sender] += msg.value;
        treasury.deposit{value: msg.value}();
        uint256 newEff = _effectiveStake(msg.sender);
        _updateVotingPower(msg.sender, oldEff, newEff);
        emit StakeDeposited(msg.sender, msg.value);
    }

    /// @notice Withdraw governance stake from voting power (does not withdraw ETH from treasury)
    /// @dev In production DAOs, stake withdrawals are time-locked or restricted. Here it's allowed to reduce voting power only.
    function withdraw(uint256 amount) external notPaused {
        require(amount > 0 && amount <= stakes[msg.sender], "Invalid amount");
        uint256 oldEff = _effectiveStake(msg.sender);
        stakes[msg.sender] -= amount;
        uint256 newEff = _effectiveStake(msg.sender);
        _updateVotingPower(msg.sender, oldEff, newEff);
        emit StakeWithdrawn(msg.sender, amount);
    }

    // --- Delegation ---
    /// @notice Delegate your voting power to `delegate`, or revoke by setting to address(0)
    /// @param delegate The address that will receive delegated voting power, or address(0) to revoke
    function setDelegate(address delegate) external notPaused {
        address current = delegateOf[msg.sender];
        if (current == delegate) return; // no-op
        // remove from current delegate
        if (current != address(0)) {
            uint256 oldEffCur = _effectiveStake(current);
            delegatedPowerReceived[current] -= stakes[msg.sender];
            uint256 newEffCur = _effectiveStake(current);
            _updateVotingPower(current, oldEffCur, newEffCur);
        }
        // set new
        delegateOf[msg.sender] = delegate;
        if (delegate != address(0)) {
            uint256 oldEffNew = _effectiveStake(delegate);
            delegatedPowerReceived[delegate] += stakes[msg.sender];
            uint256 newEffNew = _effectiveStake(delegate);
            _updateVotingPower(delegate, oldEffNew, newEffNew);
        }
        emit IGovernance.DelegationChanged(msg.sender, current, delegate);
    }

    /// @notice Read current voting power of a member
    /// @dev Returns sqrt of effective stake (stake + delegated received) without whale cap application
    /// @param member The member to read voting power for
    /// @return Voting power in integer sqrt(wei)
    function getVotingPower(address member) public view returns (uint256) {
        return _sqrt(_effectiveStake(member));
    }

    // --- Proposals ---
    /// @notice Create a new proposal. Requires minimum stake.
    /// @param recipient The target address to receive funds upon execution
    /// @param amount The amount of ETH to transfer on execution
    /// @param pType The proposal type indicating risk tier
    /// @param description A human-readable description for context
    /// @return id The unique identifier for the created proposal
    function createProposal(
        address recipient,
        uint256 amount,
        Types.ProposalType pType,
        string calldata description
    ) external onlyProposer notPaused returns (uint256 id) {
        require(stakes[msg.sender] >= minStakeToPropose, "Stake too small to propose");
        require(recipient != address(0), "Invalid recipient");
        require(bytes(description).length > 0, "Empty description");
        id = nextProposalId++;
        proposals[id] = Types.Proposal({
            id: id,
            proposer: msg.sender,
            recipient: recipient,
            amount: amount,
            pType: pType,
            state: Types.ProposalState.Pending,
            createdAt: block.timestamp,
            votingStart: 0,
            votingEnd: 0,
            forVotes: 0,
            againstVotes: 0,
            abstainVotes: 0,
            queueTime: 0,
            executeEta: 0,
            quorumPowerSnapshot: 0,
            description: description
        });
        emit ProposalCreated(id, msg.sender, recipient, amount, pType, description);
    }

    /// @notice Start voting period for a pending proposal
    /// @param id The proposal id
    /// @param votingDuration The voting window duration in seconds (1 hour to 14 days)
    function startVoting(uint256 id, uint256 votingDuration) external onlyProposer notPaused {
        Types.Proposal storage p = proposals[id];
        require(p.state == Types.ProposalState.Pending, "Not pending");
        require(p.proposer == msg.sender, "Only proposer can start");
        require(votingDuration >= 1 hours && votingDuration <= 14 days, "Invalid duration");
        p.state = Types.ProposalState.Active;
        p.votingStart = block.timestamp;
        p.votingEnd = block.timestamp + votingDuration;
        p.quorumPowerSnapshot = globalVotingPowerSum;
        emit ProposalActivated(id, p.votingStart, p.votingEnd, p.quorumPowerSnapshot);
    }

    /// @notice Cast a vote (once per voter) during Active window
    /// @param id The proposal id
    /// @param choice The vote choice (For, Against, Abstain)
    function castVote(uint256 id, Types.VoteChoice choice) external notPaused {
        Types.Proposal storage p = proposals[id];
        require(p.state == Types.ProposalState.Active, "Not active");
        require(block.timestamp >= p.votingStart && block.timestamp <= p.votingEnd, "Outside window");
        require(!hasVoted[id][msg.sender], "Already voted");
        // If delegated away, cannot vote
        require(delegateOf[msg.sender] == address(0), "Delegated: cannot vote");
        hasVoted[id][msg.sender] = true;
        uint256 voterPower = getVotingPower(msg.sender);
        // apply whale cap relative to snapshot
        uint256 capBps = maxPowerShareBps[p.pType];
        // round up the cap to avoid equality failures due to integer division
        uint256 cap = (p.quorumPowerSnapshot * capBps + 9999) / 10000;
        if (voterPower > cap) voterPower = cap;
        if (choice == Types.VoteChoice.For) {
            p.forVotes += voterPower;
        } else if (choice == Types.VoteChoice.Against) {
            p.againstVotes += voterPower;
        } else {
            p.abstainVotes += voterPower;
        }
        emit VoteCast(id, msg.sender, choice, voterPower);
    }

    /// @notice Determine if quorum met given snapshot and type
    function _quorumMet(Types.Proposal storage p) internal view returns (bool) {
        uint256 quorum = quorumBps[p.pType];
        if (p.pType == Types.ProposalType.Operational && p.amount <= operationalSmallThreshold) {
            quorum = operationalFastQuorumBps;
        }
        uint256 participation = p.forVotes + p.againstVotes + p.abstainVotes;
        return participation * 10000 >= p.quorumPowerSnapshot * quorum;
    }

    /// @notice Determine if approval threshold met
    function _approvalMet(Types.Proposal storage p) internal view returns (bool) {
        uint256 approval = approvalBps[p.pType];
        uint256 participation = p.forVotes + p.againstVotes;
        if (participation == 0) return false;
        uint256 forPctBps = (p.forVotes * 10000) / participation;
        return forPctBps >= approval;
    }

    /// @notice Queue a proposal for execution after voting ends and thresholds are met
    /// @param id The proposal id
    function queue(uint256 id) external onlyProposer notPaused {
        Types.Proposal storage p = proposals[id];
        require(p.state == Types.ProposalState.Active, "Not active");
        require(block.timestamp > p.votingEnd, "Voting not ended");
        // handle outcomes
        if (!_quorumMet(p) || !_approvalMet(p) || p.forVotes <= p.againstVotes) {
            p.state = Types.ProposalState.Defeated;
            return;
        }
        p.state = Types.ProposalState.Queued;
        p.queueTime = block.timestamp;
        uint256 delay = timelockDurations[p.pType];
        if (p.pType == Types.ProposalType.Operational && p.amount <= operationalSmallThreshold) {
            delay = operationalFastTimelock;
        }
        p.executeEta = block.timestamp + delay;
        emit ProposalQueued(id, p.executeEta);
    }

    /// @notice Cancel a queued proposal during the timelock delay (guardian only)
    /// @param id The proposal id
    function cancel(uint256 id) external onlyGuardian notPaused {
        Types.Proposal storage p = proposals[id];
        require(p.state == Types.ProposalState.Queued, "Not queued");
        require(block.timestamp < p.executeEta, "Already executable");
        p.state = Types.ProposalState.Cancelled;
        emit ProposalCancelled(id);
    }

    /// @notice Execute a queued proposal after timelock expiry (executor only)
    /// @param id The proposal id
    function execute(uint256 id) external onlyExecutor notPaused {
        Types.Proposal storage p = proposals[id];
        require(p.state == Types.ProposalState.Queued, "Not queued");
        require(block.timestamp >= p.executeEta, "Timelock not expired");
        p.state = Types.ProposalState.Executed;
        // perform funds transfer from appropriate category (maps proposal type to category)
        ITreasury(treasury).transfer(payable(p.recipient), p.amount, _categoryForType(p.pType));
        emit ProposalExecuted(id, p.recipient, p.amount);
    }

    function _categoryForType(Types.ProposalType pType) internal pure returns (Types.Category) {
        if (pType == Types.ProposalType.HighConviction) return Types.Category.HighConviction;
        if (pType == Types.ProposalType.Experimental) return Types.Category.Experimental;
        return Types.Category.Operational;
    }

    /// @notice Read the current proposal state
    /// @param id The proposal id
    /// @return The proposal state enum value
    function getProposalState(uint256 id) external view returns (Types.ProposalState) {
        return proposals[id].state;
    }
}
