// SPDX-License-Identifier: MIT
pragma solidity ^0.8.7;

/**
 * @title FundToken
 * @dev 一个简单的代币合约，实现基本的铸造、转账和余额查询功能
 * @author 开发者
 */
contract FundToken {
  // 代币名称
  string public name;
  // 代币符号
  string public symbol;
  // 代币总供应量
  uint256 public totalSupply;
  // 合约所有者地址
  address public owner;
  // 地址到余额的映射
  mapping(address => uint256) public balances;

  /**
   * @dev 构造函数，初始化代币名称、符号和所有者
   * @param _name 代币名称
   * @param _symbol 代币符号
   */
  constructor(string memory _name, string memory _symbol) {
    name = _name;
    symbol = _symbol;
    owner = msg.sender;
  }

  /**
   * @dev 修饰符：只有合约所有者才能调用
   */
  modifier onlyOwner() {
    require(msg.sender == owner, "You are not the owner");
    _;
  }

  /**
   * @dev 铸造代币函数
   * @param amountToMint 要铸造的代币数量
   * @notice 任何人都可以铸造代币，这在实际项目中通常需要权限控制
   */
  function mint(uint256 amountToMint) public {
    balances[msg.sender] += amountToMint;
    totalSupply += amountToMint;
  }

  /**
   * @dev 转账函数
   * @param payee 接收方地址
   * @param amount 转账金额
   * @notice 转账前会检查发送方余额是否充足
   */
  function transfer(address payee, uint256 amount) public {
    require(balances[msg.sender] >= amount, "Insufficient balance");
    balances[msg.sender] -= amount;
    balances[payee] += amount;
  }

  /**
   * @dev 查询指定地址的代币余额
   * @param addr 要查询的地址
   * @return 该地址的代币余额
   */
  function blanceOf(address addr) public view returns (uint256) {
    return balances[addr];
  }
}
