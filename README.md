# CryptoVentures DAO Governance System

A comprehensive governance system for CryptoVentures DAO, a decentralized investment fund with weighted voting, delegation, time-locked execution, and multi-tier treasury management.

## Overview

- Members deposit ETH into the treasury and receive governance influence via square-root voting to reduce whale dominance.
- Supports multiple proposal types (HighConviction, Experimental, Operational) with different quorum, approval thresholds, and timelocks.
- Delegation system allows proxy voting; revocable at any time.
- Full proposal lifecycle: Pending → Active → Queued → Executed/Defeated/Cancelled.
- Timelock queue with guardian cancel during delay; executor role executes approved proposals.
- Multi-tier treasury with category budgets and limits; safe transfers; edge-case handling.

## Architecture

Contracts are organized under `contracts/`:
- `access/DAOAccessControl.sol` — role-based access control and pause.
- `governance/Governance.sol` — proposals, voting, delegation, lifecycle, timelock.
- `treasury/Treasury.sol` — ETH management with category budgets and safe transfer.
- `interfaces/` — shared types and interfaces.

## Prerequisites

- Node.js v18+
- PNPM or NPM

## Setup

```bash
npm install
cp .env.example .env
# Start local chain
npx hardhat node
# In another terminal: deploy
npm run deploy
```

If you want to seed state:

```bash
# populate ACCESS_ADDRESS, TREASURY_ADDRESS, GOVERNANCE_ADDRESS in .env from deploy logs
npm run seed
```

## Testing

```bash
npm test
```

## Usage Examples

- Deposit stake:
```ts
await governance.deposit({ value: ethers.parseEther("10") });
```
- Create and activate a proposal:
```ts
const id = await governance.createProposal(recipient, amount, 0, "Invest in protocol X");
await governance.startVoting(id, 60 * 60 * 24);
```
- Vote:
```ts
await governance.castVote(id, 2); // For
```
- Queue and execute:
```ts
await governance.queue(id);
// wait until executeEta
await governance.execute(id);
```

## Design Notes

- Voting power uses sqrt of effective stake (stake + delegated received); capped per proposal type to prevent dominance.
- Quorum and approval thresholds vary by proposal type; small operational expenses use faster path.
- Delegation automatically adds voting power to delegate; delegators cannot vote while delegated.
- Execution routed through treasury; prevents double execution and enforces timelocks.

## Security Considerations

- Access Control via roles; guardian can pause and cancel queued proposals.
- Treasury transfers protected by Checks-Effects-Interactions and ReentrancyGuard.
- Inputs validated; proposal execution prevented multiple times by state machine.

## Future Improvements

- Snapshot voting power at vote start per-address to fully prevent mid-period stake changes.
- Frontend for interacting with governance contracts.
- Advanced delegation trees and off-chain voting with on-chain tally.
