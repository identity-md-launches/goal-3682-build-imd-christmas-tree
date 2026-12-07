# IMD Christmas Tree contract

`src/ImdChristmasTree.sol` is a standalone, non-upgradeable ETH contract (MIT).
No ERC token, proxy, administrator sweep, or external payment dependency.
The raw JSON ABI is `abi/ImdChristmasTree.json`.

## Local setup

Foundry 1.9.0, Solidity 0.8.30, optimizer 200 runs, Cancun EVM, metadata bytecode
hash disabled. Forge Standard Library v1.9.7 is vendored as ordinary source files
under `lib/forge-std` (MIT/Apache-2.0 licenses included; upstream:
https://github.com/foundry-rs/forge-std/tree/v1.9.7).
No OpenZeppelin or npm dependencies are needed.

```sh
forge build
forge test
forge inspect src/ImdChristmasTree.sol:ImdChristmasTree abi --json
```

## Owner checklist (before launch)

1. Deploy on Sepolia and validate integration before mainnet. Constructor
   `initialOwner` must be
   `0x48E4E74fE1d0c14404cEB57B9fec5b21329C6ec9` for the intended deployment.
   Verify the deployed bytecode, constructor and owner on the chain explorer.
   No deployment has been performed by this item.
2. Publish the judging criteria, entry deadline in UTC, payout shares, failure policy
   and settlement window. Obtain the actual choices from the owner; none are
   preconfigured. Free entries and purchase entries are equally eligible.
3. Set the future Unix timestamp with `setDeadline`, actual judging authority
   with `setJudge`, ten positional basis-point shares with
   `setWinnerSharesBps`, and positive window duration in seconds with
   `setSettlementWindow`. Set `setFailureRule` explicitly (even enum value 0).
   Shares must sum to 10,000; a zero share is permitted.
4. Publish immutable versioned slot data with all 10,000 positions and rotations;
   compute SHA-256 of the exact distributed bytes and set its nonzero version
   and digest using `setSlotData`. Check frontend bytes against this digest.
5. Read the configuration back, verify it matches the published rules, and
   call `launch()` from the owner. Settings cannot change after launch.
   Never launch on a test configuration or a placeholder judge or digest.
6. After the deadline, export wish IDs and text for the supported Swarm or
   explicitly manual judging workflow. Review ten distinct result IDs and
   their payout order, then have the frozen judge call `settle`.
   No automated Swarm integration is implemented by this contract.
7. Publish chain ID, verified contract address, ABI, finalized slot data and
   rules. No guaranteed returns. Wishes and ornament metadata are public and
   permanent; do not submit private information.

## Economic and lifecycle rules

Kinds: 1 bauble (0.001 ETH), 2 snowflake (0.002), 3 bell (0.003),
4 gift (0.005), 5 Pepe (0.008), 6 light string (0.012), 7 star (0.020).
Gas is extra. The topper is not a purchasable kind.

A valid direct referrer already owns at least one ornament, is nonzero, and
is not the buyer. Valid splits: 25% referral, 60% treasury, 10% founder,
5% operations. Invalid referral: 85% treasury, 15% owner. Both owner portions
are combined into one pull balance for the owner at purchase time. Ownership
transfers do not transfer accrued balances or change frozen configuration.
There are no multilevel rewards. Each purchase records its exact treasury
contribution. All prices divide evenly by 100.

Sale and wish entry interval: launched and block timestamp strictly less than
deadline. Settlement starts at deadline (inclusive). With RefundBuyers (0),
settlement ends at deadline + window (exclusive), and refunds start then
(inclusive); with KeepOpen (1), the judge may settle indefinitely.
**If fewer than ten wishes exist at the deadline, refunds become available
immediately under either rule**, since no new eligible wishes can be added.
This resolves the required no-lock condition without selecting a substitute judge
or winners. In every refund case, each buyer can credit only its own gift
contribution, not fees or referral amounts. Refunds and settlement exclude one
another. No owner can withdraw participant liabilities.

Settlement assigns shares by array order; each winner gets the floor of its
share, with any residual wei assigned to the last strictly positive share.
The seven fixed prices currently make even basis-point division exact.
The judge can settle only once. KeepOpen with at least ten entries intentionally
depends on the judge eventually settling; no owner override is provided.

Ordinary contract balance equals treasury + totalClaimable. All credited
amounts may be claimed independently, including during sales. External ETH
delivery uses checks-effects-interactions and a reentrancy guard. A failed
delivery reverts, preserving credit. There is no receive/fallback function.
ETH forcibly sent by EVM mechanisms outside normal calls is not revenue or
participant liability; such surplus is not withdrawable.

## ABI guide — transactions

| Function | Meaning |
|---|---|
| constructor(address initialOwner) | Initialize nonzero owner. |
| transferOwnership(address nextOwner) | Owner nominates nonzero successor; may replace nomination. |
| acceptOwnership() | Only pending successor accepts; clears pending owner. |
| setDeadline(uint256) | Owner before launch; future timestamp. |
| setJudge(address) | Owner before launch; nonzero judge. |
| setWinnerSharesBps(uint16[10]) | Owner before launch; sum exactly 10000. |
| setSettlementWindow(uint256) | Owner before launch; positive seconds, no overflow of deadline + window. |
| setFailureRule(uint8) | Owner before launch; 0 RefundBuyers, 1 KeepOpen. |
| setSlotData(uint16,bytes32) | Owner before launch; nonzero version and SHA-256 digest. |
| launch() | Owner; all required valid settings; irreversible. |
| buy(uint16 slot,uint8 kind,uint24 color,string wish,address referrer) | Payable, exact listed price; slot 0–9999 unoccupied; RGB integer color; optional wish at most 280 bytes. |
| submitWish(string wish) | No ETH payment (gas only); nonempty at most 280 bytes; one entry per address. |
| settle(uint256[10] wishIds) | Frozen judge, after deadline, permissible settlement period; ten distinct existing IDs. |
| refund() | Credit caller's own remaining treasury contribution if refunds available. |
| claim() | Withdraw caller's entire pull balance to caller. |

The first nonempty ornament wish automatically enters if the buyer has no judged
wish; subsequent ornament wishes remain displayed on ornaments only. Entries
have no purchase or referral metadata. Wish length is measured in bytes, not
characters; frontend should use UTF-8 byte length.

## ABI guide — reads

| Function | Meaning |
|---|---|
| SLOT_COUNT() | 10000. |
| MAX_WISH_BYTES() | 280. |
| owner(), pendingOwner() | Current administrator and nominated successor. |
| deadline(), judge() | Deadline timestamp and frozen settlement signer. |
| winnerSharesBps(uint256 index) | Share at index 0–9. |
| settlementWindow(), settlementEnd() | Window seconds and deadline + window. |
| failureRule(), failureRuleConfigured() | Rule enum and explicit-set flag. |
| slotData(), slotDataVersion(), slotDataSha256() | Version/digest pair or individual fields. |
| launched() | Whether launch occurred. |
| outcome() | 0 Pending, 1 Settled, 2 Refunding (set on first successful refund). |
| refundsAvailable() | True if caller may request refund, subject to having contribution. |
| treasury() | Outstanding undistributed gift pool in wei. |
| totalClaimable() | Aggregate outstanding pull credits in wei. |
| claimable(address) | Individual available pull balance in wei. |
| treasuryContribution(address) | Original gift contributions less refunds; historical after settlement, not then refundable. |
| hasWish(address) | Whether judged wish already exists. |
| price(uint8 kind), prices() | Single wei price or seven prices in kind order. |
| ornamentCount(), wishCount() | Counts of sold ornaments and judged wish entries. |
| ornaments(uint16 slot) | owner, kind, color, slot, wish; owner zero means unsold. |
| ornamentsPage(uint256 start,uint256 count) | Ornament tuples in purchase order, not slot order. |
| wishesPage(uint256 start,uint256 count) | (author, wish) tuples in entry order; ID = start + array index. |
| slotsOf(address) | All caller-specified owner's slot IDs in purchase order. |

Pages use zero-based offsets, clamp count to remaining entries, return empty
when outside range, and accept count zero. Use bounded chunks (e.g. 100) at a
consistent confirmed block for snapshot reads, then refresh on new confirmed
blocks. No log scan needed. The client can read a slot before submitting but
must handle SlotTaken if another purchase confirms first. Display only confirmed
state, not pending transactions as completed purchases.

## Events

| Event | Emitted when |
|---|---|
| OwnershipTransferStarted(owner,pendingOwner) | Owner nominates successor. |
| OwnershipTransferred(previousOwner,newOwner) | Constructor or acceptance. |
| DeadlineSet(deadline) | Deadline configured. |
| JudgeSet(judge) | Judge configured. |
| WinnerSharesSet(shares) | Ten payout shares configured. |
| SettlementWindowSet(window) | Window configured. |
| FailureRuleSet(rule) | Rule configured. |
| SlotDataSet(version,digest) | Position-data version/digest configured. |
| Launched() | Launch succeeds. |
| OrnamentBought(slot,buyer,kind,color,wish,referrer) | Purchase succeeds; referrer is effective recipient or zero. |
| WishSubmitted(wishId,author,wish) | Judged entry added (free or automatic). |
| Settled(wishIds,amount) | Pool fully credited to winners. |
| RefundingStarted() | First successful refund. |
| RefundCredited(buyer,amount) | Buyer's gift contribution credited. |
| Claimed(account,amount) | Pull balance paid (reverted if delivery fails). |

## Custom errors

All are parameterless.

| Error | Meaning |
|---|---|
| Unauthorized | Caller lacks required owner, pending-owner or judge identity. |
| InvalidAddress | Zero constructor owner or successor. |
| Frozen | Attempt to launch again or change launch settings afterward. |
| InvalidConfiguration | Missing or invalid required launch setting. |
| NotOpen | Sales or wishes outside launch-to-deadline interval. |
| InvalidSlot | Slot exceeds 9999. |
| SlotTaken | Slot already sold. |
| InvalidKind | Kind outside 1–7. |
| WrongPrice | ETH value differs from price. |
| WishTooLong | Wish exceeds 280 bytes. |
| EmptyWish | Free entry has empty text. |
| AlreadyEntered | Address already has a judged entry. |
| SettlementUnavailable | Not launched, early, refunded, already settled, or refunds available. |
| InvalidWishId | ID does not exist. |
| DuplicateWish | Repeated winner ID. |
| RefundUnavailable | Frozen policy does not permit refund at this time. |
| NothingToClaim | No pull credit or no remaining gift contribution. |
| TransferFailed | ETH receiver rejected payment; balance preserved. |
| Reentrant | Nested claim blocked. |

Malformed ABI inputs (including enum values outside the defined range) can also
revert at the Solidity ABI decoder, rather than using custom errors.

## Verification scope

Local Foundry tests use synthetic addresses and settings only. No real funds,
live deployment, live RPC calls, hosting, frontend or judging results are
claimed. Sepolia end-to-end deployment, explorer verification, actual owner
configuration, published criteria/slot data and frontend integration remain
for later items. Local tests are not an independent security audit.
