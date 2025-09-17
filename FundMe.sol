// SPDX-License-Identifier: MIT
pragma solidity ^0.8.7;

// 导入 Chainlink 价格预言机接口
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/**
 * @title FundMe
 * @dev 一个去中心化众筹智能合约，支持基于美元价值的众筹和退款机制
 * 
 * 功能特性：
 * 1. 用户可以向合约发送以太币进行众筹
 * 2. 基于 Chainlink 价格预言机进行 ETH/USD 价格转换
 * 3. 设置最小资助金额和众筹目标（以美元计算）
 * 4. 锁定期机制：锁定期结束后才能提款或退款
 * 5. 重入攻击保护
 * 6. 只有合约拥有者可以提取资金
 * 7. 众筹失败时用户可以申请退款
 * 
 * 业务逻辑：
 * - 锁定期内：项目方达到目标可以提款
 * - 锁定期后：项目方可以提款，用户未达到目标可以退款
 * 
 * @author tangys
 * @notice 这是一个教育性质的众筹合约，部署前请进行充分的安全审计
 */
contract FundMe {
    // ============ 状态变量 ============
    
    /// @notice 记录每个地址的资助金额（wei）
    /// @dev 使用 mapping 存储资助者地址到资助金额的映射
    mapping(address => uint256) public fundersToAmount;
    
    /// @notice 最小资助金额（美元）
    /// @dev 以18位小数存储，10 * 1e18 = 10 USD
    uint256 public MINIMUM_USD = 10 * 1e18;
    
    /// @notice 众筹目标金额（美元）
    /// @dev 以18位小数存储，1000 * 1e18 = 1000 USD
    uint256 constant TARGET_USD = 1000 * 1e18;
    
    /// @notice 合约部署时间戳
    /// @dev 用于计算锁定期是否结束
    uint256 public deployTimestamp;
    
    /// @notice 锁定期时长（秒）
    /// @dev 锁定期内项目方达到目标可以提款，锁定期后用户可以退款
    uint256 public lockTime;
    
    /// @notice 合约拥有者地址
    /// @dev 只有拥有者可以提取资金和转移所有权
    address public owner;
    
    /// @notice 重入攻击保护锁
    /// @dev 防止重入攻击，确保函数执行期间不被重复调用
    bool private locked;

    /// @notice Chainlink 价格预言机接口
    /// @dev 用于获取 ETH/USD 实时价格
    AggregatorV3Interface internal dataFeed;

    /// @notice 关联的 ERC20 代币合约地址
    /// @dev 用于与 FundTokenERC20 合约交互，控制权限
    address public erc20Address;

    /// @notice 项目方是否已成功提取资金
    /// @dev 用于标记众筹状态，防止重复操作和退款
    bool public getFundSuccess = false;

    // ============ 构造函数 ============
    
    /**
     * @notice 初始化众筹合约
     * @dev 设置价格预言机、合约拥有者、部署时间戳和锁定期
     * @param _lockTime 锁定期时长（秒），例如：7 * 24 * 60 * 60 = 7天
     */
    constructor(uint256 _lockTime) {
        // 初始化 Chainlink ETH/USD 价格预言机（Sepolia 测试网地址）
        dataFeed = AggregatorV3Interface(
            "0x694AA1769357215DE4FAC081bf1f309aDC325306"
        );
        
        // 设置合约部署者为拥有者
        owner = msg.sender;
        
        // 记录合约部署时间戳
        deployTimestamp = block.timestamp;
        
        // 设置锁定期时长
        lockTime = _lockTime;
    }

    // ============ 管理函数 ============
    
    /**
     * @notice 转移合约所有权
     * @dev 只有当前拥有者可以调用此函数
     * @param newOwner 新的合约拥有者地址
     */
    function transferOwnership(address newOwner) public onlyOwner {
        require(newOwner != address(0), "New owner cannot be zero address");
        owner = newOwner;
    }

    // ============ 修饰符 ============
    
    /**
     * @notice 限制函数只能被合约拥有者调用
     * @dev 用于保护关键管理函数
     */
    modifier onlyOwner() {
        require(msg.sender == owner, "You are not the owner");
        _;
    }

    /**
     * @notice 重入攻击保护修饰符
     * @dev 防止函数在执行期间被重复调用，确保状态一致性
     * @notice 使用锁机制，函数执行期间 locked = true
     */
    modifier noReentrancy() {
        require(!locked, "No reentrancy");
        locked = true;
        _;
        locked = false;
    }

    // ============ 众筹函数 ============
    
    /**
     * @notice 允许用户向合约发送以太币进行众筹
     * @dev 使用 external 修饰符，只能从合约外部调用
     *      - external: 函数只能从合约外部调用，不能在同一合约内部直接调用
     *      - 处理大量数据时更节省 Gas，因为参数不会复制到内存中，而是直接从 calldata 读取
     *      - 如需在合约内部调用，必须使用 this.fund() 的方式
     * @dev 使用 payable 修饰符，允许函数接收以太币转账
     *      - payable: 函数可以接收以太币转账
     *      - 调用此函数时，可以同时发送 ETH
     * @notice 资助金额必须大于等于最小资助金额（以美元计算）
     */
    function fund() external payable {
        // 检查资助金额是否达到最小要求（以美元计算）
        require(converEthToUsd(msg.value) >= MINIMUM_USD, "You need to send more USD");
        
        // 记录资助者的资助金额
        fundersToAmount[msg.sender] += msg.value;
    }

    // ============ 价格查询函数 ============
    
    /**
     * @notice 从 Chainlink 价格预言机获取最新的 ETH/USD 价格
     * @dev 调用 Chainlink 的 latestRoundData() 函数获取最新价格数据
     * @return answer ETH/USD 价格（8位小数）
     */
    function getChainlinkDataFeedLatestAnswer() public view returns (int) {
        // prettier-ignore
        (
            /* uint80 roundId */,        // 价格轮次ID
            int256 answer,               // ETH/USD 价格（8位小数）
            /*uint256 startedAt*/,       // 价格轮次开始时间
            /*uint256 updatedAt*/,       // 价格更新时间
            /*uint80 answeredInRound*/   // 回答该价格的轮次ID
        ) = dataFeed.latestRoundData();
        return answer;
    }

    /**
     * @notice 将 ETH 数量转换为美元价值
     * @dev Chainlink ETH/USD 价格是8位小数，ETH是18位小数
     * @param ethAmount ETH 数量（18位小数，单位：wei）
     * @return 对应的美元价值（18位小数）
     * @notice 计算过程：ETH数量(wei) × ETH价格(8位小数) × 1e10 ÷ 1e18 = USD价值(18位小数)
     */
    function converEthToUsd(uint256 ethAmount) internal view returns (uint256) {
        // 获取 ETH/USD 价格（8位小数）并转换为18位小数
        uint256 ethPrice = uint256(getChainlinkDataFeedLatestAnswer()) * 1e10;
        
        // 计算美元价值：ETH数量 × ETH价格 ÷ 1e18
        return (ethAmount * ethPrice) / 1e18;
    }

    // ============ 资金管理函数 ============
    
    /**
     * @notice 项目方提取众筹资金
     * @dev 只有合约拥有者可以调用，需要满足锁定期和目标要求
     * @notice 锁定期结束后才能提款，且必须达到众筹目标
     * @notice 使用重入攻击保护，确保资金安全
     */
    function getFund() external onlyOwner noReentrancy {
        // 检查锁定期是否结束
        require(block.timestamp >= deployTimestamp + lockTime, "Lock time not reached");
        
        // 检查是否达到众筹目标（以美元计算）
        require(converEthToUsd(address(this).balance) >= TARGET_USD, "Target not reached");
        
        // 获取合约当前余额
        uint256 amount = address(this).balance;
        require(amount > 0, "No funds to withdraw");
        
        // 使用 call 方法转账给项目方（推荐做法）
        // call 方法比 transfer 和 send 更安全，支持更复杂的调用
        (bool success, ) = payable(owner).call{value: amount}("");
        require(success, "Transfer failed");
        
        // 标记众筹成功，防止重复操作和退款
        getFundSuccess = true;
    }

    /**
     * @notice 用户申请退款
     * @dev 众筹失败时，用户可以申请退回自己的资助金额
     * @notice 只有锁定期结束后且未达到众筹目标时才能退款
     * @notice 使用重入攻击保护，防止重复退款
     */
    function reFund() external noReentrancy {  
        // 检查锁定期是否结束
        require(block.timestamp >= deployTimestamp + lockTime, "Lock time not reached");
        
        // 检查项目方是否已经提取资金
        require(!getFundSuccess, "Funds already withdrawn by owner");
        
        // 检查众筹是否未达到目标
        require(converEthToUsd(address(this).balance) < TARGET_USD, "Target reached, no refund");
        
        // 获取用户的资助金额
        uint256 amount = fundersToAmount[msg.sender];
        require(amount > 0, "You don't have any fund");
        
        // 清零用户的资助记录，防止重复退款（先清零再转账，防止重入攻击）
        fundersToAmount[msg.sender] = 0;
        
        // 使用 call 方法退款给用户
        (bool success, ) = payable(msg.sender).call{value: amount}("");
        require(success, "Refund failed");
    }
    
    // ============ 查询函数 ============
    
    /**
     * @notice 检查锁定期是否结束
     * @dev 通过比较当前时间戳与部署时间戳加锁定期时长来判断
     * @return 锁定期是否结束
     */
    function isLockPeriodOver() public view returns (bool) {
        return block.timestamp >= deployTimestamp + lockTime;
    }
    
    /**
     * @notice 获取剩余锁定期时间
     * @dev 计算距离锁定期结束还有多少秒
     * @return 剩余锁定期时间（秒），如果已结束则返回0
     */
    function getRemainingLockTime() public view returns (uint256) {
        if (isLockPeriodOver()) {
            return 0;
        }
        return (deployTimestamp + lockTime) - block.timestamp;
    }
    
    /**
     * @notice 检查众筹是否达到目标
     * @dev 通过比较当前众筹金额与目标金额来判断
     * @return 是否达到众筹目标
     */
    function isTargetReached() public view returns (bool) {
        return converEthToUsd(address(this).balance) >= TARGET_USD;
    }
    
    /**
     * @notice 获取当前众筹进度
     * @dev 将合约中的 ETH 余额转换为美元价值
     * @return 当前众筹金额的美元价值（18位小数）
     */ 
    function getCurrentFundingInUSD() public view returns (uint256) {
        return converEthToUsd(address(this).balance);
    }

    /**
     * @notice 设置关联的 ERC20 代币合约地址
     * @dev 只有合约拥有者可以调用，用于建立与 FundTokenERC20 的关联
     * @param _erc20Address ERC20 代币合约的地址
     */
    function setErc20Address(address _erc20Address) public onlyOwner {
        require(_erc20Address != address(0), "Invalid ERC20 address");
        erc20Address = _erc20Address;
    }

    /**
     * @notice 更新资助者的资助金额记录
     * @dev 只有关联的 ERC20 合约可以调用，用于代币铸造时更新资助记录
     * @param funder 资助者地址
     * @param amountToUpdate 更新后的资助金额
     * @notice 此函数用于防止重复铸造代币
     */
    function setFundersToAmount(address funder, uint256 amountToUpdate) external {
        require(msg.sender == erc20Address, "You do not have permission to set funder to amount");
        require(funder != address(0), "Invalid funder address");
        fundersToAmount[funder] = amountToUpdate;
    }
    
    /**
     * @notice 获取合约当前余额
     * @dev 返回合约中存储的以太币余额
     * @return 合约中的以太币余额（wei）
     */
    function getContractBalance() public view returns (uint256) {
        return address(this).balance;
    }
}