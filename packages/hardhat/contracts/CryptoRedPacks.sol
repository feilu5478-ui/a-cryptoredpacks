// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721.sol";

contract CryptoRedPacks is ReentrancyGuard {
    using ECDSA for bytes32;

    // 在合约顶部添加随机数相关状态变量
    uint256 private randomNonce;
    mapping(bytes32 => uint256) public redPackSeeds;
    
    // 红包结构体
    struct RedPack {
        address creator;          // 创建者地址
        RedPackType packType;     // 红包类型
        address tokenAddress;     // 代币地址(0x0表示原生币)
        uint256 totalAmount;      // 总金额
        uint256 remainingAmount;  // 剩余金额
        uint256 totalCount;       // 总数量
        uint256 remainingCount;   // 剩余数量
        uint256 createTime;       // 创建时间
        uint256 expireTime;       // 过期时间
        TaskCondition condition;  // 任务条件(如果有)
        mapping(address => bool) claimed; // 已领取记录
        mapping(address => uint256) amounts; // 领取金额记录
        address[] recipients;     // 领取者列表
    }
    
    // 红包类型
    enum RedPackType { 
        LUCKY,      // 拼手气红包
        FIXED,      // 定额红包
        TASK        // 任务红包
    }
    
    // 任务条件
    struct TaskCondition {
        TaskType taskType;    // 任务类型
        string content;       // 任务内容(问题/推文内容等)
        string answerHash;    // 答案哈希(如果是问题)
        address nftAddress;   // NFT地址(如果是NFT持有验证)
    }
    
    // 任务类型
    enum TaskType {
        NONE,       // 无任务
        SOCIAL,     // 社交任务(分享推文等)
        NFT_HOLD,   // NFT持有任务
        QUESTION    // 回答问题
    }

    // 红包基本信息结构体（用于视图函数返回）
    struct RedPackBasicInfo {
        bytes32 packId;
        address creator;
        RedPackType packType;
        address tokenAddress;
        uint256 totalAmount;
        uint256 remainingAmount;
        uint256 totalCount;
        uint256 remainingCount;
        uint256 createTime;
        uint256 expireTime;
        TaskCondition condition;
        bool isExpired;
        bool isCompleted;
    }

    // 用户领取信息结构体
    struct UserClaimInfo {
        bool hasClaimed;
        uint256 claimedAmount;
        bool canClaim;
        string claimStatus;
    }

    // 红包统计信息结构体
    struct RedPackStats {
        uint256 totalRedPacks;
        uint256 activeRedPacks;
        uint256 totalAmountDistributed;
        uint256 totalClaims;
    }
    
    // 平台设置
    address public owner;
    uint256 public platformFee; // 平台手续费(百分比)
    uint256 public minExpireTime; // 最小过期时间
    
    // 红包映射
    mapping(bytes32 => RedPack) public redPacks;
    bytes32[] public redPackList;

    // 统计信息
    uint256 public totalRedPacksCreated;
    uint256 public totalAmountDistributed;
    uint256 public totalClaims;
    
    // 事件
    event RedPackCreated(bytes32 packId, address creator, RedPackType packType, uint256 totalAmount, uint256 totalCount);
    event RedPackClaimed(bytes32 packId, address recipient, uint256 amount);
    event RedPackExpired(bytes32 packId, uint256 refundAmount);
    
    constructor(uint256 _platformFee, uint256 _minExpireTime) {
        owner = msg.sender;
        platformFee = _platformFee;
        minExpireTime = _minExpireTime;
    }
    
    // 创建红包
    function createRedPack(
        RedPackType _packType,
        address _tokenAddress,
        uint256 _totalAmount,
        uint256 _totalCount,
        uint256 _expireTime,
        TaskCondition memory _condition
    ) external payable nonReentrant returns (bytes32) {
        require(_totalAmount > 0, "Amount must be positive");
        require(_totalCount > 0, "Count must be positive");
        require(_expireTime >= block.timestamp + minExpireTime, "Expire time too short");
        
        // 处理资金
        uint256 fee = _totalAmount * platformFee / 10000;
        uint256 depositAmount = _totalAmount;
        
        if (_tokenAddress == address(0)) {
            // 原生币
            require(msg.value == depositAmount + fee, "Incorrect ETH sent");
            // 手续费转入平台
            payable(owner).transfer(fee);
        } else {
            // ERC20代币
            IERC20 token = IERC20(_tokenAddress);
            require(token.transferFrom(msg.sender, address(this), depositAmount), "Token transfer failed");
            require(token.transferFrom(msg.sender, owner, fee), "Fee transfer failed");
        }
        
        // 生成红包ID
        bytes32 packId = keccak256(abi.encodePacked(
            msg.sender,
            block.timestamp,
            _totalAmount,
            _totalCount,
            _condition.taskType,
            randomNonce++
        ));

        // 初始化随机种子
        redPackSeeds[packId] = uint256(keccak256(abi.encodePacked(
            blockhash(block.number - 1),
            block.timestamp,
            packId,
            randomNonce
        )));
        
        // 创建红包
        RedPack storage newPack = redPacks[packId];
        newPack.creator = msg.sender;
        newPack.packType = _packType;
        newPack.tokenAddress = _tokenAddress;
        newPack.totalAmount = _totalAmount;
        newPack.remainingAmount = _totalAmount;
        newPack.totalCount = _totalCount;
        newPack.remainingCount = _totalCount;
        newPack.createTime = block.timestamp;
        newPack.expireTime = _expireTime;
        
        if (_packType == RedPackType.TASK) {
            require(_condition.taskType != TaskType.NONE, "Task type required");
            newPack.condition = _condition;
        }
        
        redPackList.push(packId);
        totalRedPacksCreated++;

        emit RedPackCreated(packId, msg.sender, _packType, _totalAmount, _totalCount);
        
        return packId;
    }

    // 改进的随机数生成函数
    function _generateRandomAmount(
        bytes32 _packId,
        address _recipient,
        uint256 _remainingAmount,
        uint256 _remainingCount
    ) private returns (uint256) {
        // 更新随机种子
        redPackSeeds[_packId] = uint256(keccak256(abi.encodePacked(
            redPackSeeds[_packId],
            blockhash(block.number - 1),
            block.timestamp,
            _recipient,
            _remainingCount
        )));
        
        // 使用改进的随机算法
        uint256 random = uint256(keccak256(abi.encodePacked(
            redPackSeeds[_packId],
            _remainingAmount,
            _remainingCount
        )));
        
        if (_remainingCount == 1) {
            return _remainingAmount;
        }
        
        // 使用更公平的随机分布算法
        // 确保最小金额为1，最大不超过剩余金额的2/remainingCount
        uint256 maxPerPacket = _remainingAmount * 2 / _remainingCount;
        uint256 minAmount = 1;
        
        // 计算随机金额
        uint256 amount = (random % (maxPerPacket - minAmount + 1)) + minAmount;
        
        // 确保不会超过剩余金额
        if (amount > _remainingAmount - (_remainingCount - 1)) {
            amount = _remainingAmount - (_remainingCount - 1);
        }
        
        // 确保不会低于最小金额
        if (amount < minAmount) {
            amount = minAmount;
        }
        
        return amount;
    }
    
    // 领取红包
    function claimRedPack(
        bytes32 _packId,
        string memory _answer, // 用于问题回答
        bytes memory _socialProof // 用于社交任务验证(如签名)
    ) external nonReentrant {
        RedPack storage pack = redPacks[_packId];
        require(pack.creator != address(0), "Red pack not found");
        require(block.timestamp < pack.expireTime, "Red pack expired");
        require(!pack.claimed[msg.sender], "Already claimed");
        require(pack.remainingCount > 0, "No more red packs");
        
        // 验证任务条件
        if (pack.packType == RedPackType.TASK) {
            if (pack.condition.taskType == TaskType.QUESTION) {
                require(keccak256(abi.encodePacked(_answer)) == keccak256(abi.encodePacked(pack.condition.answerHash)), "Wrong answer");
            } else if (pack.condition.taskType == TaskType.NFT_HOLD) {
                // 简化的NFT持有验证(实际需要更复杂的验证)
                IERC721 nft = IERC721(pack.condition.nftAddress);
                require(nft.balanceOf(msg.sender) > 0, "NFT not held");
            } else if (pack.condition.taskType == TaskType.SOCIAL) {
                // 验证社交任务(如验证签名证明用户发布了推文)
                // 这里简化处理，实际需要更复杂的验证逻辑
                bytes32 messageHash = keccak256(abi.encodePacked(msg.sender, pack.condition.content));
                address signer = messageHash.recover(_socialProof);
                require(signer == msg.sender, "Invalid social proof");
            }
        }
        
        // 计算领取金额
        uint256 amount = 0;
        
        if (pack.packType == RedPackType.FIXED) {
            // 定额红包
            amount = pack.totalAmount / pack.totalCount;
        } else {
            // 使用改进的随机算法
            amount = _generateRandomAmount(
                _packId,
                msg.sender,
                pack.remainingAmount,
                pack.remainingCount
            );
        }
        
        // 更新红包状态
        pack.remainingAmount -= amount;
        pack.remainingCount -= 1;
        pack.claimed[msg.sender] = true;
        pack.amounts[msg.sender] = amount;
        pack.recipients.push(msg.sender);

        // 更新统计
        totalAmountDistributed += amount;
        totalClaims++;
        
        // 转账给领取者
        if (pack.tokenAddress == address(0)) {
            payable(msg.sender).transfer(amount);
        } else {
            IERC20 token = IERC20(pack.tokenAddress);
            require(token.transfer(msg.sender, amount), "Token transfer failed");
        }
        
        emit RedPackClaimed(_packId, msg.sender, amount);
    }
    
    // 过期红包退款
    function refundExpired(bytes32 _packId) external nonReentrant {
        RedPack storage pack = redPacks[_packId];
        require(pack.creator != address(0), "Red pack not found");
        require(block.timestamp >= pack.expireTime, "Not expired yet");
        require(pack.remainingAmount > 0, "No remaining amount");
        
        uint256 refundAmount = pack.remainingAmount;
        pack.remainingAmount = 0;
        
        if (pack.tokenAddress == address(0)) {
            payable(pack.creator).transfer(refundAmount);
        } else {
            IERC20 token = IERC20(pack.tokenAddress);
            require(token.transfer(pack.creator, refundAmount), "Token transfer failed");
        }
        
        emit RedPackExpired(_packId, refundAmount);
    }
    
    // ==================== 视图函数 ====================

    /**
     * @dev 获取红包基本信息
     */
    function getRedPackBasicInfo(bytes32 _packId) public view returns (RedPackBasicInfo memory) {
        RedPack storage pack = redPacks[_packId];
        require(pack.creator != address(0), "Red pack not found");
        
        return RedPackBasicInfo({
            packId: _packId,
            creator: pack.creator,
            packType: pack.packType,
            tokenAddress: pack.tokenAddress,
            totalAmount: pack.totalAmount,
            remainingAmount: pack.remainingAmount,
            totalCount: pack.totalCount,
            remainingCount: pack.remainingCount,
            createTime: pack.createTime,
            expireTime: pack.expireTime,
            condition: pack.condition,
            isExpired: block.timestamp >= pack.expireTime,
            isCompleted: pack.remainingCount == 0
        });
    }

    /**
     * @dev 获取用户在当前红包的领取信息
     */
    function getUserClaimInfo(bytes32 _packId, address _user) public view returns (UserClaimInfo memory) {
        RedPack storage pack = redPacks[_packId];
        require(pack.creator != address(0), "Red pack not found");

        bool hasClaimed = pack.claimed[_user];
        uint256 claimedAmount = pack.amounts[_user];
        bool canClaim = !hasClaimed && 
                       pack.remainingCount > 0 && 
                       block.timestamp < pack.expireTime;

        string memory claimStatus;
        if (hasClaimed) {
            claimStatus = "CLAIMED";
        } else if (block.timestamp >= pack.expireTime) {
            claimStatus = "EXPIRED";
        } else if (pack.remainingCount == 0) {
            claimStatus = "COMPLETED";
        } else {
            claimStatus = "AVAILABLE";
        }

        return UserClaimInfo({
            hasClaimed: hasClaimed,
            claimedAmount: claimedAmount,
            canClaim: canClaim,
            claimStatus: claimStatus
        });
    }

    /**
     * @dev 获取平台整体统计
     */
    function getPlatformStats() public view returns (RedPackStats memory) {
        uint256 activeCount = 0;
        for (uint256 i = 0; i < redPackList.length; i++) {
            RedPack storage pack = redPacks[redPackList[i]];
            if (pack.remainingCount > 0 && block.timestamp < pack.expireTime) {
                activeCount++;
            }
        }

        return RedPackStats({
            totalRedPacks: totalRedPacksCreated,
            activeRedPacks: activeCount,
            totalAmountDistributed: totalAmountDistributed,
            totalClaims: totalClaims
        });
    }

    /**
     * @dev 获取用户创建的红包列表
     */
    function getUserCreatedRedPacks(address _user) public view returns (bytes32[] memory) {
        uint256 count = 0;
        
        // 先计算数量
        for (uint256 i = 0; i < redPackList.length; i++) {
            if (redPacks[redPackList[i]].creator == _user) {
                count++;
            }
        }
        
        // 再填充数组
        bytes32[] memory userPacks = new bytes32[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < redPackList.length; i++) {
            if (redPacks[redPackList[i]].creator == _user) {
                userPacks[index] = redPackList[i];
                index++;
            }
        }
        
        return userPacks;
    }

    /**
     * @dev 获取用户领取过的红包列表
     */
    function getUserClaimedRedPacks(address _user) public view returns (bytes32[] memory) {
        uint256 count = 0;
        
        // 先计算数量
        for (uint256 i = 0; i < redPackList.length; i++) {
            if (redPacks[redPackList[i]].claimed[_user]) {
                count++;
            }
        }
        
        // 再填充数组
        bytes32[] memory claimedPacks = new bytes32[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < redPackList.length; i++) {
            if (redPacks[redPackList[i]].claimed[_user]) {
                claimedPacks[index] = redPackList[i];
                index++;
            }
        }
        
        return claimedPacks;
    }

    /**
     * @dev 获取可领取的红包列表
     */
    function getAvailableRedPacks(address _user) public view returns (bytes32[] memory) {
        uint256 count = 0;
        
        // 先计算数量
        for (uint256 i = 0; i < redPackList.length; i++) {
            RedPack storage pack = redPacks[redPackList[i]];
            if (!pack.claimed[_user] && 
                pack.remainingCount > 0 && 
                block.timestamp < pack.expireTime) {
                count++;
            }
        }
        
        // 再填充数组
        bytes32[] memory availablePacks = new bytes32[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < redPackList.length; i++) {
            RedPack storage pack = redPacks[redPackList[i]];
            if (!pack.claimed[_user] && 
                pack.remainingCount > 0 && 
                block.timestamp < pack.expireTime) {
                availablePacks[index] = redPackList[i];
                index++;
            }
        }
        
        return availablePacks;
    }

    /**
     * @dev 获取红包的详细领取记录
     */
    function getRedPackClaimDetails(bytes32 _packId) public view returns (address[] memory, uint256[] memory, uint256[] memory) {
        RedPack storage pack = redPacks[_packId];
        require(pack.creator != address(0), "Red pack not found");

        address[] memory recipients = pack.recipients;
        uint256[] memory amounts = new uint256[](recipients.length);
        uint256[] memory claimTimes = new uint256[](recipients.length); // 注意：这里需要在实际领取时记录时间戳

        for (uint256 i = 0; i < recipients.length; i++) {
            amounts[i] = pack.amounts[recipients[i]];
            // 由于原合约没有记录领取时间，这里返回0
            // 在实际应用中建议在领取时记录时间戳
            claimTimes[i] = 0;
        }

        return (recipients, amounts, claimTimes);
    }

    /**
     * @dev 检查用户是否满足任务条件（预览）
     */
    function checkTaskCondition(bytes32 _packId, address _user) public view returns (bool, string memory) {
        RedPack storage pack = redPacks[_packId];
        require(pack.creator != address(0), "Red pack not found");
        
        if (pack.packType != RedPackType.TASK) {
            return (true, "No task required");
        }
        
        if (pack.condition.taskType == TaskType.NFT_HOLD) {
            IERC721 nft = IERC721(pack.condition.nftAddress);
            bool holdsNFT = nft.balanceOf(_user) > 0;
            return (holdsNFT, holdsNFT ? "NFT requirement satisfied" : "NFT not held");
        }
        
        // 对于其他任务类型，前端需要单独验证
        return (false, "Requires manual verification");
    }
    
    // 获取红包领取者列表
    function getRecipients(bytes32 _packId) external view returns (address[] memory, uint256[] memory) {
        RedPack storage pack = redPacks[_packId];
        address[] memory recipients = pack.recipients;
        uint256[] memory amounts = new uint256[](recipients.length);
        
        for (uint256 i = 0; i < recipients.length; i++) {
            amounts[i] = pack.amounts[recipients[i]];
        }
        
        return (recipients, amounts);
    }
    
    // 获取手气最佳者
    function getLuckiestRecipient(bytes32 _packId) external view returns (address, uint256) {
        RedPack storage pack = redPacks[_packId];
        address[] memory recipients = pack.recipients;
        
        if (recipients.length == 0) {
            return (address(0), 0);
        }
        
        address luckiest = recipients[0];
        uint256 maxAmount = pack.amounts[luckiest];
        
        for (uint256 i = 1; i < recipients.length; i++) {
            if (pack.amounts[recipients[i]] > maxAmount) {
                luckiest = recipients[i];
                maxAmount = pack.amounts[luckiest];
            }
        }
        
        return (luckiest, maxAmount);
    }
    
    // 修改平台设置(仅owner)
    function setPlatformFee(uint256 _fee) external {
        require(msg.sender == owner, "Only owner");
        platformFee = _fee;
    }
    
    function setMinExpireTime(uint256 _time) external {
        require(msg.sender == owner, "Only owner");
        minExpireTime = _time;
    }
}