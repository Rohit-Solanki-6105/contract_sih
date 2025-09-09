// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import "./Counter.sol";
// import "@openzeppelin/contracts/access/Ownable.sol";
// import "@openzeppelin/contracts/utils/Counters.sol";

contract TouristSafetyContract is Ownable {
    // Counters
    uint256 private _touristIdCounter;
    uint256 private _alertIdCounter;

    // Enums
    enum TourStatus { ACTIVE, SUSPENDED, EXPIRED }
    enum AlertStatus { ACTIVE, RESOLVED }

    // Tourist struct (basic profile)
    struct Tourist {
        uint256 id;
        string touristId;     // e.g. passport no / custom id
        bytes32 dataHash;     // hash of tourist details
        uint256 registeredAt;
        bool exists;
    }

    // Tour struct (per trip)
    struct Tour {
        uint256 tourId;
        string touristId;
        uint256 issueDate;
        uint256 expiryDate;
        TourStatus status;
        bytes32 dataHash;   // optional details (itinerary, visa, etc.)
    }

    // Emergency alert struct
    struct EmergencyAlert {
        uint256 alertId;
        string touristId;
        uint256 tourId;
        bytes32 alertDataHash;
        uint256 timestamp;
        AlertStatus status;
    }

    // Storage
    mapping(string => Tourist) public tourists;
    mapping(string => mapping(uint256 => Tour)) public touristTours; // touristId -> tourId -> Tour
    mapping(uint256 => EmergencyAlert) public emergencyAlerts;

    mapping(address => bool) public authorizedIssuers;
    mapping(address => bool) public authorizedAuthorities;

    // Events
    event TouristRegistered(string indexed touristId, uint256 registeredAt);
    event TourIssued(string indexed touristId, uint256 indexed tourId, uint256 issueDate, uint256 expiryDate);
    event TourStatusChanged(string indexed touristId, uint256 indexed tourId, TourStatus status);
    event EmergencyAlertTriggered(uint256 indexed alertId, string indexed touristId, uint256 indexed tourId, uint256 timestamp);
    event EmergencyAlertResolved(uint256 indexed alertId, string indexed touristId, uint256 tourId);

    // Modifiers
    modifier onlyAuthorizedIssuer() {
        require(authorizedIssuers[msg.sender] || msg.sender == owner(), "Not authorized issuer");
        _;
    }

    modifier onlyAuthorizedAuthority() {
        require(authorizedAuthorities[msg.sender] || msg.sender == owner(), "Not authorized authority");
        _;
    }

    modifier touristExists(string memory _touristId) {
        require(tourists[_touristId].exists, "Tourist not registered");
        _;
    }

    modifier tourExists(string memory _touristId, uint256 _tourId) {
        require(touristTours[_touristId][_tourId].issueDate > 0, "Tour does not exist");
        _;
    }

    constructor() Ownable(msg.sender) {
        authorizedIssuers[msg.sender] = true;
        authorizedAuthorities[msg.sender] = true;
    }

    // -----------------
    // Tourist Functions
    // -----------------

    function registerTourist(string memory _touristId, bytes32 _dataHash) external onlyAuthorizedIssuer {
        require(!tourists[_touristId].exists, "Tourist already registered");
        
        _touristIdCounter++;
        uint256 newId = _touristIdCounter;

        tourists[_touristId] = Tourist({
            id: newId,
            touristId: _touristId,
            dataHash: _dataHash,
            registeredAt: block.timestamp,
            exists: true
        });

        emit TouristRegistered(_touristId, block.timestamp);
    }

    // -----------------
    // Tour Functions
    // -----------------

    function issueTour(
        string memory _touristId,
        bytes32 _dataHash,
        uint256 _validityDays
    ) external onlyAuthorizedIssuer touristExists(_touristId) returns (uint256 tourId) {
        require(_validityDays > 0 && _validityDays <= 365, "Invalid validity");

        Tourist storage t = tourists[_touristId];
        uint256 nextTourId = t.id + block.timestamp; // simple unique ID (could also use a counter per tourist)

        touristTours[_touristId][nextTourId] = Tour({
            tourId: nextTourId,
            touristId: _touristId,
            issueDate: block.timestamp,
            expiryDate: block.timestamp + (_validityDays * 1 days),
            status: TourStatus.ACTIVE,
            dataHash: _dataHash
        });

        emit TourIssued(_touristId, nextTourId, block.timestamp, block.timestamp + (_validityDays * 1 days));
        return nextTourId;
    }

    function verifyTour(string memory _touristId, uint256 _tourId)
        external
        view
        tourExists(_touristId, _tourId)
        returns (bool isValid, TourStatus status, uint256 expiryDate)
    {
        Tour memory tour = touristTours[_touristId][_tourId];
        isValid = (tour.status == TourStatus.ACTIVE && block.timestamp <= tour.expiryDate);
        return (isValid, tour.status, tour.expiryDate);
    }

    function updateTourStatus(string memory _touristId, uint256 _tourId, TourStatus _status)
        external
        onlyAuthorizedAuthority
        tourExists(_touristId, _tourId)
    {
        touristTours[_touristId][_tourId].status = _status;
        emit TourStatusChanged(_touristId, _tourId, _status);
    }

    function extendTour(string memory _touristId, uint256 _tourId, uint256 _additionalDays)
        external
        onlyAuthorizedIssuer
        tourExists(_touristId, _tourId)
    {
        require(_additionalDays > 0 && _additionalDays <= 180, "Invalid extension");
        touristTours[_touristId][_tourId].expiryDate += (_additionalDays * 1 days);
    }

    // -----------------
    // Alerts
    // -----------------

    function triggerEmergencyAlert(string memory _touristId, uint256 _tourId, bytes32 _alertDataHash)
        external
        touristExists(_touristId)
        tourExists(_touristId, _tourId)
        returns (uint256 alertId)
    {
        _alertIdCounter++;
        alertId = _alertIdCounter;

        emergencyAlerts[alertId] = EmergencyAlert({
            alertId: alertId,
            touristId: _touristId,
            tourId: _tourId,
            alertDataHash: _alertDataHash,
            timestamp: block.timestamp,
            status: AlertStatus.ACTIVE
        });

        emit EmergencyAlertTriggered(alertId, _touristId, _tourId, block.timestamp);
        return alertId;
    }

    function resolveEmergencyAlert(uint256 _alertId) external onlyAuthorizedAuthority {
        require(emergencyAlerts[_alertId].timestamp > 0, "Alert does not exist");
        require(emergencyAlerts[_alertId].status == AlertStatus.ACTIVE, "Alert not active");

        emergencyAlerts[_alertId].status = AlertStatus.RESOLVED;
        emit EmergencyAlertResolved(_alertId, emergencyAlerts[_alertId].touristId, emergencyAlerts[_alertId].tourId);
    }

    // -----------------
    // Admin Functions
    // -----------------

    function addAuthorizedIssuer(address _issuer) external onlyOwner {
        authorizedIssuers[_issuer] = true;
    }

    function removeAuthorizedIssuer(address _issuer) external onlyOwner {
        authorizedIssuers[_issuer] = false;
    }

    function addAuthorizedAuthority(address _authority) external onlyOwner {
        authorizedAuthorities[_authority] = true;
    }

    function removeAuthorizedAuthority(address _authority) external onlyOwner {
        authorizedAuthorities[_authority] = false;
    }
}
