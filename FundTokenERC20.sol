// SPDX-License-Identifier: MIT
pragma solidity ^0.8.7;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {FundMe} from "./FundMe.sol";

/**
 * @title FundTokenERC20
 * @dev 基于 OpenZeppelin ERC20 标准的众筹代币合约
 * 
 * 功能特性：
 * 1. 众筹参与者可以基于资助金额铸造代币
 * 2. 支持代币转账和交易
 * 3. 使用完成后可以销毁代币
 * 4. 与 FundMe 众筹合约集成
 * 
 * 业务流程：
 * 1. 用户向 FundMe 合约资助 ETH
 * 2. 众筹成功后，用户可以用资助金额铸造 FundToken 代币
 * 3. 用户可以使用代币进行转账、交易等操作
 * 4. 使用完成后，用户可以销毁代币
 * 
 * @author tangys
 * @notice 这是一个教育性质的代币合约，部署前请进行充分的安全审计
 */
contract FundTokenERC20 is ERC20 {
    /// @notice 关联的 FundMe 众筹合约实例
    /// @dev 用于获取用户的资助信息和众筹状态
    FundMe public fundMe;
    
    /**
     * @dev 构造函数，初始化代币和 FundMe 合约地址
     * @param _fundMeAddress FundMe 合约的地址
     * @notice 代币名称：FundToken，符号：FT
     */
    constructor(address _fundMeAddress) ERC20("FundToken", "FT") {
        // 检查地址有效性
        require(_fundMeAddress != address(0), "Invalid FundMe address");
        
        // 检查是否为合约地址
        require(_fundMeAddress.code.length > 0, "Address is not a contract");
        
        // 初始化 FundMe 合约实例
        fundMe = FundMe(_fundMeAddress);
    }

    /**
     * @dev 铸造代币函数
     * @param amountToMint 要铸造的代币数量
     * @notice 只有众筹成功且用户有足够资助金额时才能铸造
     * @notice 铸造后会自动扣除用户的资助记录
     */
    function mint(uint256 amountToMint) public {
        // 检查用户是否有足够的资助金额
        require(fundMe.fundersToAmount(msg.sender) >= amountToMint, "You don't have enough fund");
        
        // 检查众筹是否成功（项目方是否已提取资金）
        require(fundMe.getFundSuccess(), "The fund is not success");
        
        // 铸造代币给用户
        _mint(msg.sender, amountToMint);
        
        // 设置 ERC20 合约地址到 FundMe（用于权限控制）
        fundMe.setErc20Address(address(this));
        
        // 扣除用户的资助记录，防止重复铸造
        fundMe.setFundersToAmount(msg.sender, fundMe.fundersToAmount(msg.sender) - amountToMint);
    }

    /**
     * @dev 销毁代币函数（claim 功能）
     * @param amountToClaim 要销毁的代币数量
     * @notice 只有众筹成功且用户有足够代币余额时才能销毁
     * @notice 销毁后代币将从用户账户中永久移除
     */
    function claim(uint256 amountToClaim) public {
        // 检查用户是否有足够的代币余额
        require(balanceOf(msg.sender) >= amountToClaim, "You don't have enough balance");
        
        // 检查众筹是否成功
        require(fundMe.getFundSuccess(), "The fund is not success");
        
        // 销毁用户的代币
        _burn(msg.sender, amountToClaim);
    }
}