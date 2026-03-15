# ChalkChain

ChalkChain is a Clarity smart contract deployed on the Stacks blockchain that coordinates collaborative academic governance. It enables educators, institutions, and stakeholders to propose, vote on, and ratify academic content selections, teaching method adoptions, and learning standard ratifications through a stake-weighted, on-chain governance system.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Architecture](#architecture)
  - [Proposal Types](#proposal-types)
  - [Proposal Lifecycle](#proposal-lifecycle)
  - [Voting Mechanics](#voting-mechanics)
  - [Quorum and Approval Thresholds](#quorum-and-approval-thresholds)
  - [Stake System](#stake-system)
  - [Reputation System](#reputation-system)
- [Contract Functions](#contract-functions)
  - [Member Management](#member-management)
  - [Proposal Submission](#proposal-submission)
  - [Voting](#voting)
  - [Finalisation and Ratification](#finalisation-and-ratification)
  - [Admin Functions](#admin-functions)
  - [Read-Only Functions](#read-only-functions)
- [Error Codes](#error-codes)
- [Constants Reference](#constants-reference)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Security Considerations](#security-considerations)

---

## Overview

ChalkChain provides a decentralized governance layer for academic communities. Members join by staking STX tokens, submit proposals for curricular or pedagogical changes, and vote using stake-weighted ballots. Proposals that meet quorum and approval thresholds are marked as passed, after which any member may trigger their permanent ratification into an on-chain catalogue.

The contract enforces voting durations calibrated to the Stacks block cadence (approximately ten minutes per block), with longer deliberation windows for higher-stakes decisions such as learning standard ratification.

---

## Features

- Three distinct proposal types with separate voting durations and quorum requirements
- Stake-weighted voting where a member's voting power equals their staked micro-STX balance
- Anti-double-vote enforcement via on-chain vote records
- Self-vote prevention: proposers cannot vote on their own proposals
- Vote delegation: members may delegate their voting weight to another member
- Stake locking during active proposals to prevent vote manipulation
- Live outcome preview before a proposal's voting window closes
- Permanent ratified-content catalogue stored on-chain
- Reputation scoring that rewards successful proposers
- Admin slash mechanism for removing malicious members, with slashed funds retained as treasury
- Subject-area indexing enabling querying of proposals by academic subject

---

## Architecture

### Proposal Types

| Type | Constant | Description |
|------|----------|-------------|
| Academic Content Selection | `PROPOSAL-TYPE-CONTENT` (`u1`) | Selecting textbooks, curricula, or educational materials |
| Teaching Method Adoption | `PROPOSAL-TYPE-METHOD` (`u2`) | Adopting specific pedagogical approaches or frameworks |
| Learning Standard Ratification | `PROPOSAL-TYPE-STANDARD` (`u3`) | Ratifying learning outcomes, competency standards, or benchmarks |

### Proposal Lifecycle

```
Submitted (STATUS-ACTIVE)
    |
    |-- voting window open --
    |
    v
finalize-proposal called after voting-ends-at block
    |
    |-- quorum not met, or approval < 60%  --> STATUS-REJECTED
    |
    |-- quorum met AND approval >= 60%     --> STATUS-PASSED
                                                   |
                                               ratify-proposal called
                                                   |
                                               STATUS-RATIFIED + added to catalogue

Alternatively: proposer cancels during active window --> STATUS-CANCELLED
```

### Voting Mechanics

- Each member casts exactly one vote per proposal: `for` (u1), `against` (u2), or `abstain` (u3).
- Voting weight equals the member's current staked STX balance at the time of the vote.
- Abstain votes count toward quorum but not toward the approval ratio.
- Vote delegation is recorded on-chain; the delegate votes on behalf of the delegator using their own stake weight (off-chain coordination is expected for the delegated weight to be exercised correctly, as the contract records delegation intent).

### Quorum and Approval Thresholds

Quorum is computed as a percentage of `total-staked` across all members.

| Proposal Type | Voting Duration | Quorum | Approval |
|---------------|----------------|--------|----------|
| Content | ~1 day (144 blocks) | 30% of total stake | 60% of votes cast |
| Method | ~2 days (288 blocks) | 40% of total stake | 60% of votes cast |
| Standard | ~5 days (720 blocks) | 50% of total stake | 60% of votes cast |

### Stake System

- Minimum stake to join and vote: **0.1 STX** (100,000 micro-STX)
- Minimum stake to submit a proposal: **1 STX** (1,000,000 micro-STX)
- When a proposal is submitted, the proposer's stake is locked until the voting window closes.
- Members may add stake at any time with `add-stake`.
- Stake may be withdrawn once it is no longer locked.

### Reputation System

Members begin with a reputation score of 100. Successful proposal outcomes increase reputation:

- Proposal finalised as passed: +10 reputation
- Proposal ratified into the catalogue: +25 reputation

---

## Contract Functions

### Member Management

---

#### `join`

```clarity
(define-public (join (stake-amount uint)) (response bool uint))
```

Registers the caller as a ChalkChain member by transferring `stake-amount` micro-STX from the caller to the contract.

| Parameter | Type | Description |
|-----------|------|-------------|
| `stake-amount` | `uint` | Amount of micro-STX to stake. Must be >= 100,000 (0.1 STX). |

Returns `(ok true)` on success. Fails if the caller is already a member or the stake amount is below the minimum.

---

#### `add-stake`

```clarity
(define-public (add-stake (additional uint)) (response bool uint))
```

Increases the caller's existing stake by transferring `additional` micro-STX to the contract.

| Parameter | Type | Description |
|-----------|------|-------------|
| `additional` | `uint` | Additional micro-STX to stake. Must be > 0. |

Returns `(ok true)` on success. Caller must already be a member.

---

#### `withdraw-stake`

```clarity
(define-public (withdraw-stake (amount uint)) (response bool uint))
```

Withdraws unlocked stake back to the caller's wallet.

| Parameter | Type | Description |
|-----------|------|-------------|
| `amount` | `uint` | micro-STX to withdraw. Must be > 0 and <= current stake. |

Returns `(ok true)` on success. Fails if the stake is still locked due to an active proposal.

---

#### `delegate-vote`

```clarity
(define-public (delegate-vote (delegate principal)) (response bool uint))
```

Records on-chain that the caller delegates their voting intent to `delegate`. Both caller and delegate must be members. Self-delegation is not allowed.

| Parameter | Type | Description |
|-----------|------|-------------|
| `delegate` | `principal` | The member receiving the delegation. |

Returns `(ok true)` on success.

---

#### `remove-delegation`

```clarity
(define-public (remove-delegation) (response bool uint))
```

Removes the caller's existing delegation record. Caller must be a member.

Returns `(ok true)` on success.

---

### Proposal Submission

All three submission functions share the same parameter set and differ only in the proposal type they assign internally.

---

#### `submit-content-proposal`

```clarity
(define-public (submit-content-proposal
    (title (string-ascii 128))
    (description (string-ascii 512))
    (subject-area (string-ascii 64))
    (grade-level (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount uint))
  (response uint uint))
```

Submits an academic content selection proposal. Voting window is approximately 1 day (144 blocks).

| Parameter | Type | Description |
|-----------|------|-------------|
| `title` | `string-ascii 128` | Short title for the proposal. |
| `description` | `string-ascii 512` | Detailed description of the proposed content. |
| `subject-area` | `string-ascii 64` | Academic subject (e.g., "Mathematics", "Biology"). |
| `grade-level` | `string-ascii 32` | Target grade or level (e.g., "Grade 9", "Undergraduate"). |
| `reference-uri` | `string-ascii 256` | IPFS CID or URL pointing to supporting material. |
| `stake-amount` | `uint` | micro-STX to stake on the proposal. Must be >= 1,000,000 (1 STX) and <= current stake. |

Returns `(ok proposal-id)` on success.

---

#### `submit-method-proposal`

```clarity
(define-public (submit-method-proposal
    (title (string-ascii 128))
    (description (string-ascii 512))
    (subject-area (string-ascii 64))
    (grade-level (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount uint))
  (response uint uint))
```

Submits a teaching method adoption proposal. Voting window is approximately 2 days (288 blocks). Parameters are identical to `submit-content-proposal`.

Returns `(ok proposal-id)` on success.

---

#### `submit-standard-proposal`

```clarity
(define-public (submit-standard-proposal
    (title (string-ascii 128))
    (description (string-ascii 512))
    (subject-area (string-ascii 64))
    (grade-level (string-ascii 32))
    (reference-uri (string-ascii 256))
    (stake-amount uint))
  (response uint uint))
```

Submits a learning standard ratification proposal. Voting window is approximately 5 days (720 blocks). Parameters are identical to `submit-content-proposal`.

Returns `(ok proposal-id)` on success.

---

#### `cancel-proposal`

```clarity
(define-public (cancel-proposal (proposal-id uint)) (response bool uint))
```

Cancels an active proposal. Only the original proposer may cancel. Cancellation is not possible after the voting window closes.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the proposal to cancel. |

Returns `(ok true)` on success.

---

### Voting

---

#### `cast-vote`

```clarity
(define-public (cast-vote (proposal-id uint) (vote-choice uint)) (response bool uint))
```

Casts a stake-weighted vote on an active proposal.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the proposal to vote on. |
| `vote-choice` | `uint` | `u1` = for, `u2` = against, `u3` = abstain. |

Rules enforced:

- Caller must be a member with at least 0.1 STX staked.
- Proposal must be active and within its voting window.
- Caller must not have already voted on this proposal.
- Proposers cannot vote on their own proposals.

Returns `(ok true)` on success.

---

### Finalisation and Ratification

---

#### `finalize-proposal`

```clarity
(define-public (finalize-proposal (proposal-id uint)) (response uint uint))
```

Settles the outcome of a proposal after its voting window has closed. Anyone may call this function. It evaluates quorum and approval thresholds and transitions the proposal to `STATUS-PASSED` or `STATUS-REJECTED`. Reputation is awarded to the proposer if the proposal passes.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the proposal to finalise. |

Returns `(ok status)` where status is `u2` (PASSED) or `u3` (REJECTED).

---

#### `ratify-proposal`

```clarity
(define-public (ratify-proposal (proposal-id uint)) (response uint uint))
```

Ratifies a passed proposal and permanently records it in the on-chain catalogue. Any member may call this once a proposal holds `STATUS-PASSED`. The proposer receives an additional +25 reputation.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | The ID of the passed proposal to ratify. |

Returns `(ok catalogue-id)` on success, where `catalogue-id` is the new entry's ID in the ratified catalogue.

---

### Admin Functions

---

#### `slash-member`

```clarity
(define-public (slash-member (target principal) (reason (string-ascii 128))) (response uint uint))
```

Removes a malicious member and confiscates their entire stake. Slashed funds are retained in the contract as a treasury reserve. Only the contract owner may call this.

| Parameter | Type | Description |
|-----------|------|-------------|
| `target` | `principal` | The member to slash. |
| `reason` | `string-ascii 128` | Human-readable reason for slashing (logged in the transaction). |

Returns `(ok slashed-amount)` on success.

---

#### `withdraw-treasury`

```clarity
(define-public (withdraw-treasury (amount uint) (recipient principal)) (response bool uint))
```

Transfers funds from the contract treasury (accumulated slashed stakes) to a recipient address. Only the contract owner may call this.

| Parameter | Type | Description |
|-----------|------|-------------|
| `amount` | `uint` | micro-STX to transfer. Must be > 0. |
| `recipient` | `principal` | Destination address for the funds. |

Returns `(ok true)` on success.

---

### Read-Only Functions

---

#### `get-proposal`

```clarity
(define-read-only (get-proposal (proposal-id uint)) (optional { ... }))
```

Returns the full proposal record for a given ID, or `none` if not found.

---

#### `get-member`

```clarity
(define-read-only (get-member (who principal)) (optional { ... }))
```

Returns the full member record for a given principal, or `none` if not a member.

---

#### `get-vote-record`

```clarity
(define-read-only (get-vote-record (proposal-id uint) (voter principal)) (optional { ... }))
```

Returns the vote record for a specific voter on a specific proposal, or `none` if no vote has been cast.

---

#### `get-catalogue-entry`

```clarity
(define-read-only (get-catalogue-entry (catalogue-id uint)) (optional { ... }))
```

Returns a ratified catalogue entry by its catalogue ID, or `none` if not found.

---

#### `get-subject-proposals`

```clarity
(define-read-only (get-subject-proposals (subject-area (string-ascii 64))) (optional { proposal-ids: (list 20 uint) }))
```

Returns up to 20 proposal IDs indexed under a given subject area string.

---

#### `get-delegation`

```clarity
(define-read-only (get-delegation (delegator principal)) (optional { delegate: principal }))
```

Returns the delegation record for a given delegator, or `none` if no delegation is set.

---

#### `get-stats`

```clarity
(define-read-only (get-stats) { total-members: uint, total-staked: uint, total-proposals: uint, total-ratified: uint })
```

Returns global contract statistics: total member count, total staked micro-STX, total proposals ever submitted, and total ratified catalogue entries.

---

#### `is-voting-open`

```clarity
(define-read-only (is-voting-open (proposal-id uint)) bool)
```

Returns `true` if the proposal exists, is active, and is still within its voting window.

---

#### `preview-outcome`

```clarity
(define-read-only (preview-outcome (proposal-id uint))
  (response {
    status: uint,
    votes-for: uint,
    votes-against: uint,
    votes-abstain: uint,
    total-votes: uint,
    quorum-needed: uint,
    quorum-met: bool,
    for-pct-bps: uint,
    would-pass: bool,
    blocks-remaining: uint
  } uint))
```

Returns a live tally snapshot for any proposal, including whether quorum is currently met, the current approval percentage in basis points, a `would-pass` boolean, and the number of blocks remaining in the voting window.

---

#### `can-submit-proposal`

```clarity
(define-read-only (can-submit-proposal (who principal))
  (response { eligible: bool, stake: uint, locked-until: uint } uint))
```

Returns whether a member is currently eligible to submit a proposal (sufficient stake and stake not locked), along with their current stake and the block height until which their stake is locked.

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller is not permitted to perform this action. |
| `u101` | `ERR-NOT-FOUND` | The requested resource does not exist. |
| `u102` | `ERR-ALREADY-EXISTS` | Resource already exists (e.g., already a member). |
| `u103` | `ERR-ALREADY-VOTED` | Caller has already voted on this proposal. |
| `u104` | `ERR-VOTING-CLOSED` | The voting window has closed or the proposal is not active. |
| `u105` | `ERR-VOTING-OPEN` | Action requires the voting window to be closed. |
| `u106` | `ERR-INVALID-PARAM` | A parameter value is invalid or out of range. |
| `u107` | `ERR-NOT-MEMBER` | Caller is not a registered member. |
| `u108` | `ERR-QUORUM-NOT-MET` | Quorum was not reached (used in outcome evaluation). |
| `u109` | `ERR-ALREADY-RATIFIED` | Proposal has already been ratified. |
| `u110` | `ERR-PROPOSAL-REJECTED` | Proposal did not pass and cannot be ratified. |
| `u111` | `ERR-INSUFFICIENT-STAKE` | Stake amount is below the required minimum. |
| `u112` | `ERR-STAKE-LOCKED` | Stake is locked and cannot be withdrawn yet. |
| `u113` | `ERR-SELF-VOTE` | A proposer attempted to vote on their own proposal, or self-delegation was attempted. |

---

## Constants Reference

| Constant | Value | Description |
|----------|-------|-------------|
| `MIN-STAKE-VOTE` | 100,000 micro-STX | Minimum stake to join and cast votes (0.1 STX). |
| `MIN-STAKE-PROPOSAL` | 1,000,000 micro-STX | Minimum stake required to submit a proposal (1 STX). |
| `VOTING-DURATION-CONTENT` | 144 blocks | ~1 day voting window for content proposals. |
| `VOTING-DURATION-METHOD` | 288 blocks | ~2 day voting window for method proposals. |
| `VOTING-DURATION-STANDARD` | 720 blocks | ~5 day voting window for standard proposals. |
| `QUORUM-CONTENT` | 3000 bps | 30% of total staked weight required for content quorum. |
| `QUORUM-METHOD` | 4000 bps | 40% of total staked weight required for method quorum. |
| `QUORUM-STANDARD` | 5000 bps | 50% of total staked weight required for standard quorum. |
| `APPROVAL-THRESHOLD` | 6000 bps | 60% of votes cast must be "for" for a proposal to pass. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for Clarinet's JavaScript test runner)
- A Stacks-compatible wallet (e.g., [Leather](https://leather.io/)) for mainnet or testnet deployment

### Clone the Repository

```bash
git clone https://github.com/your-org/chalkchain.git
cd chalkchain
```

### Install Clarinet

Follow the official Clarinet installation guide for your operating system:

```bash
# macOS via Homebrew
brew install clarinet

# Or via cargo
cargo install clarinet
```

Verify the installation:

```bash
clarinet --version
```

### Initialize the Project (if starting from scratch)

```bash
clarinet new chalkchain
cd chalkchain
```

Place `ChalkChain.clar` in the `contracts/` directory and register it in `Clarinet.toml`:

```toml
[contracts.ChalkChain]
path = "contracts/ChalkChain.clar"
clarity_version = 2
epoch = "2.5"
```

### Check the Contract

```bash
clarinet check
```

This validates Clarity syntax and type correctness. All checks must pass before deployment.

---

## Testing

Clarinet supports both Clarity-native unit tests and JavaScript/TypeScript integration tests using Vitest.

### Run All Tests

```bash
clarinet test
```

### Write a Unit Test (Clarity)

Place test files in `tests/` with a `.test.clar` extension. Example:

```clarity
;; tests/chalkchain.test.clar

(define-public (test-join-and-vote)
  (begin
    ;; Simulate a member joining
    (unwrap-panic (contract-call? .ChalkChain join u1000000))
    ;; Verify member record exists
    (asserts! (is-some (contract-call? .ChalkChain get-member tx-sender)) (err u0))
    (ok true)
  )
)
```

### Run the Clarinet Console (Interactive REPL)

```bash
clarinet console
```

In the console you can call contract functions interactively against a simulated chain:

```clarity
::set_tx_sender ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM
(contract-call? .ChalkChain join u1000000)
(contract-call? .ChalkChain get-stats)
```

---

## Deployment

### Testnet Deployment

1. Configure your testnet account in `settings/Testnet.toml` with the deployer address and funded wallet.

2. Obtain testnet STX from the [Stacks testnet faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

3. Deploy using Clarinet:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Confirm deployment in the [Stacks Explorer (testnet)](https://explorer.hiro.so/?chain=testnet) by searching for your contract address.

### Mainnet Deployment

> Deploying to mainnet incurs real STX transaction fees. Audit the contract thoroughly before proceeding.

1. Configure your mainnet account in `settings/Mainnet.toml`.

2. Generate the deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Review the generated plan in `.deployments/` to confirm all parameters.

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. The contract will be published at:

```
SP<YOUR-ADDRESS>.ChalkChain
```

### Post-Deployment Verification

After deployment, call `get-stats` to confirm the contract is live and initialized:

```bash
curl -s "https://api.mainnet.hiro.so/v2/contracts/call-read/SP<YOUR-ADDRESS>/ChalkChain/get-stats" \
  -H "Content-Type: application/json" \
  -d '{"sender": "SP<YOUR-ADDRESS>", "arguments": []}'
```

---

## Security Considerations

- **Stake locking**: The proposer's stake is locked for the duration of their proposal's voting window. This prevents stake withdrawal attacks that could reduce quorum retroactively.
- **Self-vote prevention**: Proposers are explicitly barred from voting on their own proposals to prevent self-interest bias.
- **Slashing**: The contract owner holds unilateral slashing authority over any member. This is a privileged capability that should be exercised only through a multi-sig or governance-controlled owner address in production.
- **Subject index cap**: The subject-area proposal index is capped at 20 entries per subject. Proposals submitted beyond this limit are still fully functional but will not appear in subject queries.
- **Quorum measurement**: Quorum is measured against the total staked balance at the time of finalization, not at the time the proposal was created. Rapid changes in total stake near the end of a voting window can affect outcome.
- **No on-chain delegation enforcement**: The delegation map records intent only. The delegate must personally call `cast-vote` using their own stake weight. Ensure off-chain coordination accompanies delegation.
- **Clarity version**: The contract targets Clarity 2 on Stacks epoch 2.5 or later. Deploying on earlier epochs may result in incompatibilities.