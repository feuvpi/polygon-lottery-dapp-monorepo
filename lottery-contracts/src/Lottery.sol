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
    uint256 public maxTicketsPerRound;
    uint256 public roundDuration;
    
    // Round management
    uint256 public roundStartTime;
    bool public isRoundActive;
    
    // Fee structure (basis points: 100 = 1%)
    uint256 public constant HOUSE_FEE_BPS = 500; // 5%
    uint256 public constant VRF_FEE_BPS = 100; // 1%
    uint256 public constant PRIZE_POOL_BPS = 9400; // 94%
    
    // Player management
    mapping(uint256 => address[]) public roundPlayers;
    mapping(uint256 => mapping(address => uint256)) public ticketsPerPlayer;
    
    // Prize distribution
    mapping(uint256 => address) public roundWinners;
    mapping(uint256 => uint256) public roundPrizes;
    mapping(address => uint256) public pendingWithdrawals;
    
    // ============ EVENTS ============
    
    event RoundStarted(uint256 indexed round, uint256 startTime);
    event TicketPurchased(uint256 indexed round, address indexed player, uint256 ticketCount);
    event WinnerSelected(uint256 indexed round, address indexed winner, uint256 prize);
    event PrizeClaimed(address indexed winner, uint256 amount);
    
    // ============ CONSTRUCTOR ============
    
    /**
     * @dev Initialize the lottery with configuration
     * @param _ticketPrice Price per ticket in wei
     * @param _maxTicketsPerRound Maximum tickets per round
     * @param _roundDuration Round duration in seconds
     */
    constructor(
        uint256 _ticketPrice,
        uint256 _maxTicketsPerRound,
        uint256 _roundDuration
    ) Ownable(msg.sender) {
        require(_ticketPrice > 0, "Ticket price must be greater than 0");
        require(_maxTicketsPerRound > 0, "Max tickets must be greater than 0");
        require(_roundDuration > 0, "Round duration must be greater than 0");
        
        ticketPrice = _ticketPrice;
        maxTicketsPerRound = _maxTicketsPerRound;
        roundDuration = _roundDuration;
        currentRound = 0; // Changed from 1 since _startNewRound increments it
        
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
        emit RoundStarted(currentRound, roundStartTime);
    }
    
    // ============ PUBLIC/EXTERNAL FUNCTIONS ============
    
    /**
     * @dev Get current round prize pool
     */
    function getCurrentPrizePool() public view returns (uint256) {
        return address(this).balance;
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
}