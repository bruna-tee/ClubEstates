# ClubEstates

Private member-only venues with access control and event hosting on the Stacks blockchain.

---

## Overview

ClubEstates is a Clarity smart contract that powers a permissioned club ecosystem. Members join at tiered subscription levels, venue owners register private locations, and organizers host ticketed events. Access to venues and events is enforced on-chain based on membership tier and status. Protocol fees are collected automatically, and revenue flows transparently from ticket sales to event organizers.

---

## Features

- **Three-tier membership system** — Standard, Premium, and VIP tiers with monthly subscription pricing
- **Tier-gated venue access** — Venues define a minimum tier requirement enforced at check-in and event RSVP
- **Event lifecycle management** — Full state machine from open through closed, completed, or cancelled
- **Ticketed RSVPs with refunds** — Members pay ticket prices on-chain; cancellations return funds minus the protocol fee; cancelled events receive full refunds
- **Tier upgrades mid-cycle** — Pro-rated cost calculation lets members upgrade without losing remaining subscription time
- **Venue ratings** — Active members rate venues on a 1–5 scale; aggregate averages are stored on-chain
- **Referral tracking** — Optional referrer ID at join time accumulates referral records and reward accounting
- **Attendance marking** — Organizers and venue owners mark members as attended, boosting member reputation scores
- **Protocol treasury** — Configurable fee (basis points, max 10%) collected on memberships, tickets, and refunds, withdrawable by the contract owner
- **Admin controls** — Contract owner can suspend/reinstate members, adjust tier prices, and modify the protocol fee

---

## Contract Architecture

### Constants

| Name | Value | Description |
|---|---|---|
| `TIER-STANDARD` | `u1` | Standard membership tier |
| `TIER-PREMIUM` | `u2` | Premium membership tier |
| `TIER-VIP` | `u3` | VIP membership tier |
| `STATUS-ACTIVE` | `u1` | Member in good standing |
| `STATUS-SUSPENDED` | `u2` | Member suspended by admin |
| `STATUS-EXPIRED` | `u3` | Membership past expiry block |
| `EVENT-OPEN` | `u1` | Event accepting RSVPs |
| `EVENT-CLOSED` | `u2` | Event closed to new RSVPs |
| `EVENT-CANCELLED` | `u3` | Event cancelled; refunds available |
| `EVENT-COMPLETED` | `u4` | Event finished; revenue paid out |
| `BLOCKS-PER-YEAR` | `u52560` | ~365 days at 144 blocks/day |
| `BLOCKS-PER-MONTH` | `u4380` | ~30 days at 144 blocks/day |

### Data Variables

| Variable | Default | Description |
|---|---|---|
| `next-member-id` | `u1` | Auto-incrementing member ID counter |
| `next-venue-id` | `u1` | Auto-incrementing venue ID counter |
| `next-event-id` | `u1` | Auto-incrementing event ID counter |
| `protocol-fee-bps` | `u200` | Protocol fee in basis points (2%) |
| `treasury-balance` | `u0` | Accumulated protocol fees in uSTX |
| `total-members` | `u0` | Total registered members |
| `total-venues` | `u0` | Total registered venues |
| `total-events` | `u0` | Total created events |
| `tier-standard-price` | `u10000000` | 10 STX per month |
| `tier-premium-price` | `u25000000` | 25 STX per month |
| `tier-vip-price` | `u50000000` | 50 STX per month |

### Data Maps

| Map | Key | Description |
|---|---|---|
| `members` | `member-id` | Full member record |
| `member-address-index` | `address` | Reverse lookup from principal to member ID |
| `venues` | `venue-id` | Full venue record |
| `venue-name-index` | `name` | Uniqueness index for venue names |
| `events` | `event-id` | Full event record |
| `rsvps` | `event-id, member-id` | RSVP record including payment amount |
| `venue-access-log` | `venue-id, member-id, access-block` | Check-in log entries |
| `venue-ratings` | `venue-id, member-id` | One rating per member per venue |
| `referral-rewards` | `referrer-id` | Referral count and accumulated reward totals |

---

## Error Codes

| Code | Constant | Meaning |
|---|---|---|
| `u100` | `ERR-NOT-AUTHORIZED` | Caller does not have permission |
| `u101` | `ERR-ALREADY-MEMBER` | Address is already registered |
| `u102` | `ERR-NOT-MEMBER` | Address has no membership record |
| `u103` | `ERR-MEMBER-SUSPENDED` | Member account is suspended |
| `u104` | `ERR-VENUE-NOT-FOUND` | Venue ID does not exist |
| `u105` | `ERR-VENUE-INACTIVE` | Venue has been deactivated |
| `u106` | `ERR-EVENT-NOT-FOUND` | Event ID does not exist |
| `u107` | `ERR-EVENT-FULL` | Event has reached capacity |
| `u108` | `ERR-EVENT-NOT-OPEN` | Event is not in OPEN status |
| `u109` | `ERR-ALREADY-RSVP` | Member already has an RSVP for this event |
| `u110` | `ERR-NO-RSVP` | No RSVP found for this member and event |
| `u111` | `ERR-INSUFFICIENT-FUNDS` | Caller STX balance too low |
| `u112` | `ERR-INVALID-PARAM` | Parameter failed validation |
| `u113` | `ERR-VENUE-EXISTS` | A venue with that name already exists |
| `u114` | `ERR-EVENT-PAST` | Requested event block is in the past |
| `u115` | `ERR-TRANSFER-FAILED` | STX transfer did not succeed |
| `u116` | `ERR-TIER-NOT-FOUND` | Tier constant is unrecognized |
| `u117` | `ERR-ACCESS-DENIED` | Member tier too low for this resource |
| `u118` | `ERR-REFUND-FAILED` | Refund transfer did not succeed |

---

## Public Functions

### Membership Management

#### `join-club`

Registers the calling principal as a new member.

| Parameter | Type | Description |
|---|---|---|
| `display-name` | `string-ascii 64` | Display name for the member |
| `tier` | `uint` | Membership tier (1 = Standard, 2 = Premium, 3 = VIP) |
| `months` | `uint` | Subscription duration, 1–12 months |
| `referrer-id` | `(optional uint)` | Optional member ID of the referring member |

- Collects `tier-price * months` in uSTX from the caller
- Applies the protocol fee and optionally records a referral reward entry
- Sets membership expiry as `stacks-block-height + (months * BLOCKS-PER-MONTH)`
- Returns `(ok member-id)` on success

#### `renew-membership`

Extends or restores the calling member's subscription.

| Parameter | Type | Description |
|---|---|---|
| `tier` | `uint` | Desired tier for the renewal period |
| `months` | `uint` | Number of months to add, 1–12 |

- If the membership has expired, the new period begins at the current block; otherwise it extends from the existing expiry
- Suspended members cannot renew
- Returns `(ok new-expiry-block)`

#### `upgrade-tier`

Upgrades the caller's tier within the current subscription period.

| Parameter | Type | Description |
|---|---|---|
| `new-tier` | `uint` | Must be numerically higher than the current tier |

- Calculates a pro-rated cost based on the price difference and remaining blocks
- Membership must be active and not yet expired
- Returns `(ok new-tier)`

---

### Venue Management

#### `register-venue`

Registers a new venue. Caller must be an active Premium or VIP member.

| Parameter | Type | Description |
|---|---|---|
| `name` | `string-ascii 64` | Unique venue name |
| `description` | `string-ascii 256` | Venue description |
| `location` | `string-ascii 128` | Physical or virtual location string |
| `capacity` | `uint` | Maximum occupancy |
| `min-tier` | `uint` | Minimum membership tier required to enter |

- Returns `(ok venue-id)`

#### `update-venue`

Updates mutable venue fields. Caller must be the venue owner.

| Parameter | Type | Description |
|---|---|---|
| `venue-id` | `uint` | ID of the venue to update |
| `description` | `string-ascii 256` | New description |
| `location` | `string-ascii 128` | New location |
| `capacity` | `uint` | New capacity |
| `min-tier` | `uint` | New minimum tier |

- Returns `(ok true)`

#### `set-venue-active`

Activates or deactivates a venue. Caller must be the venue owner or the contract owner.

| Parameter | Type | Description |
|---|---|---|
| `venue-id` | `uint` | Target venue ID |
| `active` | `bool` | `true` to activate, `false` to deactivate |

- Returns `(ok true)`

#### `log-venue-access`

Records a check-in attempt by the calling member at a venue. Grants access if the member's tier meets the venue minimum.

| Parameter | Type | Description |
|---|---|---|
| `venue-id` | `uint` | Venue to check in to |

- Writes an entry to `venue-access-log` keyed by `venue-id`, `member-id`, and current block height
- Returns `(ok true)` if access is granted, `ERR-ACCESS-DENIED` otherwise

#### `rate-venue`

Submits a rating for a venue. Each member may rate each venue once.

| Parameter | Type | Description |
|---|---|---|
| `venue-id` | `uint` | Venue to rate |
| `rating` | `uint` | Integer from 1 to 5 inclusive |

- Updates the venue's cumulative `rating-sum` and `rating-count`
- Returns `(ok true)`

---

### Event Management

#### `create-event`

Creates a new event at a venue. Caller must be an active member and either the venue owner or a VIP member.

| Parameter | Type | Description |
|---|---|---|
| `venue-id` | `uint` | Hosting venue ID |
| `title` | `string-ascii 64` | Event title |
| `description` | `string-ascii 256` | Event description |
| `event-block` | `uint` | Block height at which the event occurs (must be in the future) |
| `capacity` | `uint` | Maximum attendees; cannot exceed venue capacity |
| `ticket-price` | `uint` | Price in uSTX per ticket; use `u0` for free events |
| `min-tier` | `uint` | Minimum member tier to RSVP; must be >= venue's `min-tier` |

- Returns `(ok event-id)`

#### `rsvp-event`

Reserves a spot for the calling member at an event.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Event to RSVP to |

- Transfers `ticket-price` uSTX from the caller to the contract if the price is non-zero
- Event must be in OPEN status, not yet at its event block, and under capacity
- Member tier must meet the event's `min-tier`
- Returns `(ok true)`

#### `cancel-rsvp`

Cancels the calling member's RSVP and issues a partial refund.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Event to cancel RSVP for |

- Refund amount is the original ticket price minus the protocol fee
- Event must still be OPEN and in the future
- Returns `(ok refund-amount)`

#### `mark-attended`

Marks a member as having attended an event. Caller must be the event organizer, venue owner, or contract owner.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Target event |
| `member-id` | `uint` | Member to mark as attended |

- Adds 5 reputation points to the member's record
- Returns `(ok true)`

#### `close-event`

Stops new RSVPs from being accepted. Caller must be the organizer, venue owner, or contract owner.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Event to close |

- Transitions status from `EVENT-OPEN` to `EVENT-CLOSED`
- Returns `(ok true)`

#### `complete-event`

Finalizes the event and pays ticket revenue to the organizer. Can only be called at or after the event block.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Event to complete |

- Deducts the protocol fee from total revenue; transfers the remainder to the organizer
- Transitions status to `EVENT-COMPLETED`
- Returns `(ok payout-amount)`

#### `cancel-event`

Cancels an event before completion. Caller must be the organizer, venue owner, or contract owner.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Event to cancel |

- Transitions status to `EVENT-CANCELLED`; does not automatically issue refunds
- Returns `(ok true)`

#### `claim-cancelled-event-refund`

Claims a full refund for the calling member on a cancelled event.

| Parameter | Type | Description |
|---|---|---|
| `event-id` | `uint` | Cancelled event to claim refund from |

- Deletes the RSVP record to prevent duplicate claims
- Returns `(ok paid-amount)`

---

### Admin Functions

#### `suspend-member`

Suspends a member account. Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `member-id` | `uint` | Member to suspend |

- Returns `(ok true)`

#### `reinstate-member`

Reinstates a suspended member. Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `member-id` | `uint` | Member to reinstate |

- Returns `(ok true)`

#### `set-protocol-fee`

Updates the protocol fee rate. Contract owner only. Maximum value is `u1000` (10%).

| Parameter | Type | Description |
|---|---|---|
| `new-fee-bps` | `uint` | New fee in basis points |

- Returns `(ok true)`

#### `set-tier-price`

Updates the monthly subscription price for a tier. Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `tier` | `uint` | Tier to update (1, 2, or 3) |
| `new-price` | `uint` | New price in uSTX per month |

- Returns `(ok true)`

#### `withdraw-treasury`

Transfers accumulated protocol fees to the contract owner. Contract owner only.

| Parameter | Type | Description |
|---|---|---|
| `amount` | `uint` | Amount in uSTX to withdraw |

- Returns `(ok amount)`

---

## Read-Only Functions

| Function | Parameters | Returns |
|---|---|---|
| `get-member` | `member-id uint` | Member record or `none` |
| `get-member-by-principal` | `addr principal` | Member record or `none` |
| `get-member-id` | `addr principal` | Member ID or `none` |
| `get-venue` | `venue-id uint` | Venue record or `none` |
| `get-venue-by-name` | `name string-ascii 64` | Venue record or `none` |
| `get-event` | `event-id uint` | Event record or `none` |
| `get-rsvp` | `event-id uint, member-id uint` | RSVP record or `none` |
| `has-rsvp` | `event-id uint, addr principal` | `bool` |
| `check-venue-access` | `venue-id uint, addr principal` | `bool` — true if member meets tier requirement |
| `get-protocol-fee-bps` | none | Current fee in basis points |
| `get-treasury-balance` | none | uSTX balance in treasury |
| `get-totals` | none | `{ members, venues, events }` |
| `get-tier-prices` | none | `{ standard, premium, vip }` in uSTX |
| `get-venue-rating` | `venue-id uint` | Average rating as `(optional uint)` |
| `get-referral-stats` | `referrer-id uint` | `{ total-referrals, total-rewards }` |
| `is-member-active` | `addr principal` | `bool` |
| `get-membership-expiry` | `addr principal` | Expiry block as `(optional uint)` |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (for frontend/testing scripts)
- [Stacks CLI](https://docs.hiro.so/get-started/command-line-interface) (for mainnet/testnet deployment)

### Clone and Initialize

```bash
git clone https://github.com/your-org/club-estates.git
cd club-estates
clarinet check
```

`clarinet check` parses and type-checks all Clarity contracts in the project. Resolve any reported errors before proceeding.

### Project Structure

```
club-estates/
  contracts/
    club-estates.clar       # Main contract
  tests/
    club-estates_test.ts    # Clarinet unit tests
  Clarinet.toml             # Project manifest
  settings/
    Devnet.toml             # Local devnet configuration
    Testnet.toml            # Testnet configuration
    Mainnet.toml            # Mainnet configuration
```

---

## Running Tests

```bash
clarinet test
```

To run with coverage:

```bash
clarinet test --coverage
```

---

## Local Development

Start a local Clarinet console session with the contract pre-deployed:

```bash
clarinet console
```

Example session:

```clarity
;; Join as a Standard member for 1 month
(contract-call? .club-estates join-club "alice" u1 u1 none)

;; Register a venue (requires Premium tier)
;; First join as Premium
(contract-call? .club-estates join-club "bob" u2 u1 none)
(contract-call? .club-estates register-venue "The Lounge" "A private lounge" "123 Main St" u50 u1)

;; Create an event at venue ID 1
(contract-call? .club-estates create-event u1 "Opening Night" "Grand opening" u1000 u30 u5000000 u1)

;; RSVP to event ID 1
(contract-call? .club-estates rsvp-event u1)
```

---

## Deployment

### Testnet

1. Configure your deployer account in `settings/Testnet.toml` with a funded testnet address.
2. Deploy using the Stacks CLI or Clarinet:

```bash
clarinet deployments generate --testnet --low-cost
clarinet deployments apply --testnet
```

Or with the Stacks CLI directly:

```bash
stx deploy_contract contracts/club-estates.clar club-estates \
  --testnet \
  --privateKey <YOUR_PRIVATE_KEY> \
  --fee 2000
```

3. Confirm the deployment on the [Hiro Explorer (Testnet)](https://explorer.hiro.so/?chain=testnet).

### Mainnet

1. Ensure the deployer wallet holds sufficient STX to cover deployment fees.
2. Review all constants (tier prices, protocol fee, block rate assumptions) before deploying.
3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

5. Confirm the deployment on the [Hiro Explorer (Mainnet)](https://explorer.hiro.so/).

---

## Security Considerations

- The `CONTRACT-OWNER` is set to `tx-sender` at deployment time and cannot be changed. Deploy from a secure, dedicated wallet.
- The protocol fee ceiling is enforced at 10% (`u1000` basis points) and cannot be exceeded at the contract level.
- RSVP records are deleted upon refund or cancellation to prevent double-claims.
- Venue access and event eligibility checks are performed atomically within each transaction.
- Membership expiry is evaluated against `stacks-block-height` at the time of each call; there is no off-chain component required for expiry enforcement.
- Event revenue is held in the contract until `complete-event` is called; organizers should call this promptly after the event block to receive funds.

---

## License

MIT