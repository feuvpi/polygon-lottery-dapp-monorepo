// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title Polygon Lottery DApp
 * @dev A decentralized lottery system on Polygon
 */
contract Lottery is Ownable, ReentrancyGuard {
    // ============ STATE VARIABLES ============
    
    // Lottery configuration
    uint256 public ticketPrice;
    uint256 public currentRound;
    uint256 public maxTicketsPerPlayer;      // Per-player limit
    uint256 public minTicketsForDraw;        // Minimum tickets to execute draw
    uint256 public nextDrawTime;             // Scheduled draw time
    
    // Round management
    uint256 public roundStartTime;
    bool public isRoundActive;
    
     // Fee structure (basis points: 100 = 1%)
    uint256 public constant PRIZE_POOL_BPS = 9000;      // 90%
    uint256 public constant HOUSE_FEE_BPS = 700;        // 7%
    uint256 public constant AUTOMATION_FEE_BPS = 200;   // 2%
    uint256 public constant VRF_FEE_BPS = 100;          // 1%
    
     // Player management
    mapping(uint256 => address[]) public roundPlayers;
    mapping(uint256 => mapping(address => uint256)) public ticketsPerPlayer;
    mapping(uint256 => uint256) public totalTicketsPerRound;
    
    // Prize distribution
    mapping(uint256 => address) public roundWinners;
    mapping(uint256 => uint256) public roundPrizes;
    mapping(address => uint256) public pendingWithdrawals;

    // Fee reserves
    uint256 public accumulatedHouseFees;
    uint256 public automationFeeReserve;
    uint256 public vrfFeeReserve;

    
    // ============ EVENTS ============
    
event RoundStarted(uint256 indexed round, uint256 startTime, uint256 nextDrawTime);
   event TicketPurchased(
        uint256 indexed round, 
        address indexed player, 
        uint256 ticketCount,
        uint256 totalPlayerTickets,
        uint256 totalRoundTickets
    );
    event WinnerSelected(uint256 indexed round, address indexed winner, uint256 prize);
    event PrizeClaimed(address indexed winner, uint256 amount);

    // ============ ERRORS ============
    
    error RoundNotActive();
    error InvalidTicketCount();
    error IncorrectPayment();
    error ExceedsPlayerLimit();
    error DrawImminent();
    error NoTicketsPurchased();

    
    // ============ CONSTRUCTOR ============

   /**
     * @dev Initialize the lottery with configuration
     * @param _ticketPrice Price per ticket in wei (e.g., 1 ether = 1 MATIC)
     * @param _maxTicketsPerPlayer Maximum tickets per player per round
     * @param _minTicketsForDraw Minimum tickets required to execute draw
     */
    constructor(
        uint256 _ticketPrice,
        uint256 _maxTicketsPerPlayer,
        uint256 _minTicketsForDraw
    ) Ownable(msg.sender) {
        require(_ticketPrice > 0, "Ticket price must be greater than 0");
        require(_maxTicketsPerPlayer > 0, "Max tickets per player must be greater than 0");
        require(_minTicketsForDraw > 0, "Min tickets for draw must be greater than 0");
        
        ticketPrice = _ticketPrice;
        maxTicketsPerPlayer = _maxTicketsPerPlayer;
        minTicketsForDraw = _minTicketsForDraw;
        currentRound = 0;
        
        // Start the first round
        _startNewRound();
    }

    
    // ============ INTERNAL FUNCTIONS ============
    
    /**
     * @dev Internal function to start a new round
     */
    function _startNewRound() internal {
        currentRound++;
        roundStartTime = block.timestamp;
        isRoundActive = true;
        nextDrawTime = _calculateNextDrawTime();
        
        emit RoundStarted(currentRound, roundStartTime, nextDrawTime);
    }

    /**
     * @dev Calculate next draw time (Monday or Thursday at 8 PM UTC)
     */
    function _calculateNextDrawTime() internal view returns (uint256) {
        uint256 currentTime = block.timestamp;
        
        // Get day of week (0=Sunday, 1=Monday, ..., 6=Saturday)
        uint256 dayOfWeek = ((currentTime / 1 days) + 4) % 7;
        uint256 currentHour = (currentTime % 1 days) / 1 hours;
        
        uint256 daysUntilNextDraw;
        
        if (dayOfWeek == 1) {  // Monday
            daysUntilNextDraw = (currentHour < 20) ? 0 : 3;  // Today or Thursday
        } else if (dayOfWeek == 4) {  // Thursday
            daysUntilNextDraw = (currentHour < 20) ? 0 : 4;  // Today or next Monday
        } else if (dayOfWeek == 0) {  // Sunday
            daysUntilNextDraw = 1;  // Monday
        } else if (dayOfWeek < 4) {  // Tuesday-Wednesday
            daysUntilNextDraw = 4 - dayOfWeek;  // This Thursday
        } else {  // Friday-Saturday
            daysUntilNextDraw = (7 - dayOfWeek) + 1;  // Next Monday
        }
        
        // Calculate exact timestamp for 8 PM (20:00 UTC)
        uint256 todayMidnight = (currentTime / 1 days) * 1 days;
        return todayMidnight + (daysUntilNextDraw * 1 days) + 20 hours;
    }


    // ============ PUBLIC/EXTERNAL FUNCTIONS ============
    
        /**
     * @dev Purchase lottery tickets
     * @param ticketCount Number of tickets to purchase
     */
    function buyTickets(uint256 ticketCount) external payable nonReentrant {
        // Validate round is active
        if (!isRoundActive) revert RoundNotActive();
        
        // Validate ticket count
        if (ticketCount == 0) revert InvalidTicketCount();
        
        // Check draw isn't imminent (5 minutes before draw)
        if (block.timestamp >= nextDrawTime - 5 minutes) revert DrawImminent();
        
        // Validate payment
        uint256 requiredPayment = ticketCount * ticketPrice;
        if (msg.value != requiredPayment) revert IncorrectPayment();
        
        // Check player cap
        uint256 currentPlayerTickets = ticketsPerPlayer[currentRound][msg.sender];
        if (currentPlayerTickets + ticketCount > maxTicketsPerPlayer) {
            revert ExceedsPlayerLimit();
        }
        
        // Add player to round if first purchase
        if (currentPlayerTickets == 0) {
            roundPlayers[currentRound].push(msg.sender);
        }
        
        // Update ticket counts
        ticketsPerPlayer[currentRound][msg.sender] = currentPlayerTickets + ticketCount;
        totalTicketsPerRound[currentRound] += ticketCount;
        
        // Emit event
        emit TicketPurchased(
            currentRound,
            msg.sender,
            ticketCount,
            ticketsPerPlayer[currentRound][msg.sender],
            totalTicketsPerRound[currentRound]
        );
    }


   /**
     * @dev Get current round prize pool (90% of total sales)
     */
    function getCurrentPrizePool() public view returns (uint256) {
        uint256 totalSales = totalTicketsPerRound[currentRound] * ticketPrice;
        return (totalSales * PRIZE_POOL_BPS) / 10000;
    }

        /**
     * @dev Get total sales for current round
     */
    function getCurrentRoundTotalSales() public view returns (uint256) {
        return totalTicketsPerRound[currentRound] * ticketPrice;
    }
    
    /**
     * @dev Get number of players in current round
     */
    function getCurrentRoundPlayerCount() public view returns (uint256) {
        return roundPlayers[currentRound].length;
    }
    
    /**
     * @dev Get tickets purchased by a player in current round
     */
    function getPlayerTickets(address player) public view returns (uint256) {
        return ticketsPerPlayer[currentRound][player];
    }

        /**
     * @dev Get time remaining until draw
     */
    function getTimeUntilDraw() public view returns (uint256) {
        if (block.timestamp >= nextDrawTime) return 0;
        return nextDrawTime - block.timestamp;
    }

        /**
     * @dev Check if tickets can be purchased
     */
    function canBuyTickets() public view returns (bool) {
        return isRoundActive && block.timestamp < nextDrawTime - 5 minutes;
    }

        /**
     * @dev Get comprehensive round information
     */
    function getCurrentRoundInfo() external view returns (
        uint256 round,
        uint256 totalTickets,
        uint256 totalPlayers,
        uint256 prizePool,
        uint256 drawTime,
        uint256 timeRemaining,
        bool active,
        bool canBuy
    ) {
        round = currentRound;
        totalTickets = totalTicketsPerRound[currentRound];
        totalPlayers = roundPlayers[currentRound].length;
        prizePool = getCurrentPrizePool();
        drawTime = nextDrawTime;
        timeRemaining = getTimeUntilDraw();
        active = isRoundActive;
        canBuy = canBuyTickets();
    }

        /**
     * @dev Get player's ticket information
     */
    function getMyTicketInfo() external view returns (
        uint256 ticketCount,
        uint256 remainingAllowance,
        uint256 potentialCost
    ) {
        ticketCount = ticketsPerPlayer[currentRound][msg.sender];
        remainingAllowance = maxTicketsPerPlayer - ticketCount;
        potentialCost = remainingAllowance * ticketPrice;
    }




}