// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @notice Shared Christmas tree; all monetary obligations are pull balances.
contract ImdChristmasTree {
    enum FailureRule {
        RefundBuyers,
        KeepOpen
    }
    enum Outcome {
        Pending,
        Settled,
        Refunding
    }

    struct Ornament {
        address owner;
        uint8 kind;
        uint24 color;
        uint16 slot;
        string wish;
    }

    struct Wish {
        address author;
        string wish;
    }

    error Unauthorized();
    error InvalidAddress();
    error Frozen();
    error InvalidConfiguration();
    error NotOpen();
    error InvalidSlot();
    error SlotTaken();
    error InvalidKind();
    error WrongPrice();
    error WishTooLong();
    error EmptyWish();
    error AlreadyEntered();
    error SettlementUnavailable();
    error InvalidWishId();
    error DuplicateWish();
    error RefundUnavailable();
    error NothingToClaim();
    error TransferFailed();
    error Reentrant();

    event OwnershipTransferStarted(address indexed owner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event DeadlineSet(uint256 deadline);
    event JudgeSet(address indexed judge);
    event WinnerSharesSet(uint16[10] shares);
    event SettlementWindowSet(uint256 window);
    event FailureRuleSet(FailureRule rule);
    event SlotDataSet(uint16 version, bytes32 digest);
    event Launched();
    event OrnamentBought(
        uint16 indexed slot, address indexed buyer, uint8 kind, uint24 color, string wish, address indexed referrer
    );
    event WishSubmitted(uint256 indexed wishId, address indexed author, string wish);
    event Settled(uint256[10] wishIds, uint256 amount);
    event RefundingStarted();
    event RefundCredited(address indexed buyer, uint256 amount);
    event Claimed(address indexed account, uint256 amount);

    uint16 public constant SLOT_COUNT = 10_000;
    uint256 public constant MAX_WISH_BYTES = 280;

    address public owner;
    address public pendingOwner;
    uint256 public deadline;
    address public judge;
    uint16[10] public winnerSharesBps;
    uint256 public settlementWindow;
    FailureRule public failureRule;
    bool public failureRuleConfigured;
    uint16 public slotDataVersion;
    bytes32 public slotDataSha256;
    bool public launched;
    Outcome public outcome;

    uint256 public treasury;
    uint256 public totalClaimable;
    mapping(address => uint256) public claimable;
    mapping(address => uint256) public treasuryContribution;
    mapping(address => bool) public hasWish;
    mapping(uint16 => Ornament) public ornaments;
    mapping(address => uint16[]) private ownedSlots;
    uint16[] private soldSlots;
    Wish[] private wishes;
    bool private entered;

    constructor(address initialOwner) {
        if (initialOwner == address(0)) revert InvalidAddress();
        owner = initialOwner;
        emit OwnershipTransferred(address(0), initialOwner);
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier beforeLaunch() {
        if (launched) revert Frozen();
        _;
    }

    modifier duringSales() {
        if (!launched || block.timestamp >= deadline) revert NotOpen();
        _;
    }

    modifier nonReentrant() {
        if (entered) revert Reentrant();
        entered = true;
        _;
        entered = false;
    }

    function transferOwnership(address nextOwner) external onlyOwner {
        if (nextOwner == address(0)) revert InvalidAddress();
        pendingOwner = nextOwner;
        emit OwnershipTransferStarted(owner, nextOwner);
    }

    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert Unauthorized();
        address previous = owner;
        owner = msg.sender;
        pendingOwner = address(0);
        emit OwnershipTransferred(previous, msg.sender);
    }

    function setDeadline(uint256 value) external onlyOwner beforeLaunch {
        if (value <= block.timestamp || settlementWindow > type(uint256).max - value) revert InvalidConfiguration();
        deadline = value;
        emit DeadlineSet(value);
    }

    function setJudge(address value) external onlyOwner beforeLaunch {
        if (value == address(0)) revert InvalidConfiguration();
        judge = value;
        emit JudgeSet(value);
    }

    function setWinnerSharesBps(uint16[10] calldata shares) external onlyOwner beforeLaunch {
        uint256 sum = 0;
        for (uint256 i; i < 10; ++i) {
            sum += shares[i];
        }
        if (sum != 10_000) revert InvalidConfiguration();
        winnerSharesBps = shares;
        emit WinnerSharesSet(shares);
    }

    function setSettlementWindow(uint256 value) external onlyOwner beforeLaunch {
        if (value == 0 || value > type(uint256).max - deadline) revert InvalidConfiguration();
        settlementWindow = value;
        emit SettlementWindowSet(value);
    }

    function setFailureRule(FailureRule value) external onlyOwner beforeLaunch {
        failureRule = value;
        failureRuleConfigured = true;
        emit FailureRuleSet(value);
    }

    function setSlotData(uint16 version, bytes32 digest) external onlyOwner beforeLaunch {
        if (version == 0 || digest == bytes32(0)) revert InvalidConfiguration();
        slotDataVersion = version;
        slotDataSha256 = digest;
        emit SlotDataSet(version, digest);
    }

    function slotData() external view returns (uint16 version, bytes32 digest) {
        return (slotDataVersion, slotDataSha256);
    }

    function launch() external onlyOwner beforeLaunch {
        uint256 sum = 0;
        for (uint256 i; i < 10; ++i) {
            sum += winnerSharesBps[i];
        }
        if (
            deadline <= block.timestamp || judge == address(0) || sum != 10_000 || settlementWindow == 0
                || settlementWindow > type(uint256).max - deadline || !failureRuleConfigured || slotDataVersion == 0
                || slotDataSha256 == bytes32(0)
        ) {
            revert InvalidConfiguration();
        }
        launched = true;
        emit Launched();
    }

    function price(uint8 kind) public pure returns (uint256) {
        if (kind == 1) return 0.001 ether;
        if (kind == 2) return 0.002 ether;
        if (kind == 3) return 0.003 ether;
        if (kind == 4) return 0.005 ether;
        if (kind == 5) return 0.008 ether;
        if (kind == 6) return 0.012 ether;
        if (kind == 7) return 0.02 ether;
        revert InvalidKind();
    }

    function prices() external pure returns (uint256[7] memory values) {
        for (uint8 i = 1; i <= 7; ++i) {
            values[i - 1] = price(i);
        }
    }

    function buy(uint16 slot, uint8 kind, uint24 color, string calldata wish, address referrer)
        external
        payable
        duringSales
    {
        if (slot >= SLOT_COUNT) revert InvalidSlot();
        if (ornaments[slot].owner != address(0)) revert SlotTaken();
        if (msg.value != price(kind)) revert WrongPrice();
        if (bytes(wish).length > MAX_WISH_BYTES) revert WishTooLong();

        // Check eligibility before recording this purchase.
        bool valid = referrer != address(0) && referrer != msg.sender && ownedSlots[referrer].length != 0;
        uint256 gift = msg.value * 60 / 100;
        uint256 referral = msg.value * 25 / 100;
        if (valid) {
            _credit(referrer, referral);
        } else {
            gift += referral;
            referrer = address(0);
        }
        // Both fee portions accrue to the owner at purchase time.
        _credit(owner, msg.value - gift - (valid ? referral : 0));
        treasury += gift;
        treasuryContribution[msg.sender] += gift;

        ornaments[slot] = Ornament(msg.sender, kind, color, slot, wish);
        ownedSlots[msg.sender].push(slot);
        soldSlots.push(slot);
        emit OrnamentBought(slot, msg.sender, kind, color, wish, referrer);
        if (bytes(wish).length != 0 && !hasWish[msg.sender]) _submitWish(msg.sender, wish);
    }

    function submitWish(string calldata wish) external duringSales {
        if (hasWish[msg.sender]) revert AlreadyEntered();
        if (bytes(wish).length == 0) revert EmptyWish();
        if (bytes(wish).length > MAX_WISH_BYTES) revert WishTooLong();
        _submitWish(msg.sender, wish);
    }

    function _submitWish(address author, string calldata wish) private {
        hasWish[author] = true;
        uint256 id = wishes.length;
        wishes.push(Wish(author, wish));
        emit WishSubmitted(id, author, wish);
    }

    function _credit(address account, uint256 amount) private {
        claimable[account] += amount;
        totalClaimable += amount;
    }

    function settlementEnd() public view returns (uint256) {
        return deadline + settlementWindow;
    }

    /// @notice Fewer than ten candidates makes settlement impossible permanently.
    /// Refunds then become available at the deadline regardless of failure rule.
    function refundsAvailable() public view returns (bool) {
        if (!launched || outcome == Outcome.Settled || block.timestamp < deadline) return false;
        return outcome == Outcome.Refunding || wishes.length < 10
            || (failureRule == FailureRule.RefundBuyers && block.timestamp >= settlementEnd());
    }

    function settle(uint256[10] calldata wishIds) external {
        if (msg.sender != judge) revert Unauthorized();
        if (!launched || block.timestamp < deadline || outcome != Outcome.Pending || refundsAvailable()) {
            revert SettlementUnavailable();
        }
        uint256 lastPositive = 0;
        for (uint256 i; i < 10; ++i) {
            if (wishIds[i] >= wishes.length) revert InvalidWishId();
            for (uint256 j; j < i; ++j) {
                if (wishIds[i] == wishIds[j]) revert DuplicateWish();
            }
            if (winnerSharesBps[i] != 0) lastPositive = i;
        }

        outcome = Outcome.Settled;
        uint256 amount = treasury;
        treasury = 0;
        uint256 remaining = amount;
        for (uint256 i; i < 10; ++i) {
            uint256 payout = i == lastPositive ? remaining : amount * winnerSharesBps[i] / 10_000;
            remaining -= payout;
            _credit(wishes[wishIds[i]].author, payout);
        }
        emit Settled(wishIds, amount);
    }

    /// @notice Move the caller's original gift contributions into their pull balance.
    function refund() external {
        if (!refundsAvailable()) revert RefundUnavailable();
        uint256 amount = treasuryContribution[msg.sender];
        if (amount == 0) revert NothingToClaim();
        if (outcome != Outcome.Refunding) {
            outcome = Outcome.Refunding;
            emit RefundingStarted();
        }
        treasuryContribution[msg.sender] = 0;
        treasury -= amount;
        _credit(msg.sender, amount);
        emit RefundCredited(msg.sender, amount);
    }

    function claim() external nonReentrant {
        uint256 amount = claimable[msg.sender];
        if (amount == 0) revert NothingToClaim();
        claimable[msg.sender] = 0;
        totalClaimable -= amount;
        emit Claimed(msg.sender, amount);
        (bool success,) = payable(msg.sender).call{value: amount}("");
        if (!success) revert TransferFailed();
    }

    function ornamentCount() external view returns (uint256) {
        return soldSlots.length;
    }

    function wishCount() external view returns (uint256) {
        return wishes.length;
    }

    function slotsOf(address account) external view returns (uint16[] memory) {
        return ownedSlots[account];
    }

    function ornamentsPage(uint256 start, uint256 count) external view returns (Ornament[] memory page) {
        uint256 length = _pageLength(soldSlots.length, start, count);
        page = new Ornament[](length);
        for (uint256 i; i < length; ++i) {
            page[i] = ornaments[soldSlots[start + i]];
        }
    }

    function wishesPage(uint256 start, uint256 count) external view returns (Wish[] memory page) {
        uint256 length = _pageLength(wishes.length, start, count);
        page = new Wish[](length);
        for (uint256 i; i < length; ++i) {
            page[i] = wishes[start + i];
        }
    }

    function _pageLength(uint256 size, uint256 start, uint256 count) private pure returns (uint256) {
        if (start >= size) return 0;
        uint256 available = size - start;
        return count < available ? count : available;
    }
}
