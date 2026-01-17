import { ethers } from "hardhat";

async function main() {
  const [deployer] = await ethers.getSigners();
  console.log("Deploying with:", deployer.address);

  // Deploy Access Control
  const Access = await ethers.getContractFactory("DAOAccessControl");
  const access = await Access.deploy(deployer.address);
  await access.waitForDeployment();
  console.log("DAOAccessControl:", await access.getAddress());

  // Deploy Treasury with temporary governance (zero); will update to real governance
  const TreasuryFactory = await ethers.getContractFactory("Treasury");
  const treasury = await TreasuryFactory.deploy(await access.getAddress(), ethers.ZeroAddress);
  await treasury.waitForDeployment();
  console.log("Treasury:", await treasury.getAddress());

  // Deploy Governance pointing to treasury
  const GovernanceFactory = await ethers.getContractFactory("Governance");
  const governance = await GovernanceFactory.deploy(await access.getAddress(), await treasury.getAddress());
  await governance.waitForDeployment();
  console.log("Governance:", await governance.getAddress());

  // Update treasury governance to the newly deployed governance address
  await (await treasury.updateGovernance(await governance.getAddress())).wait();
  console.log("Treasury bound to governance:", await treasury.getAddress());

  // Optionally, you may want to wire the governance with the bound treasury
  // For demo, we will just use the bound treasury address going forward

  // Grant roles
  const PROPOSER_ROLE = await access.PROPOSER_ROLE();
  const EXECUTOR_ROLE = await access.EXECUTOR_ROLE();
  const TREASURER_ROLE = await access.TREASURER_ROLE();
  const GUARDIAN_ROLE = await access.GUARDIAN_ROLE();

  await (await access.grantRole(PROPOSER_ROLE, deployer.address)).wait();
  await (await access.grantRole(EXECUTOR_ROLE, deployer.address)).wait();
  await (await access.grantRole(TREASURER_ROLE, deployer.address)).wait();
  await (await access.grantRole(GUARDIAN_ROLE, deployer.address)).wait();

  // Configure treasury category limits and budgets
  await (await treasury.setCategoryLimit(0, ethers.parseEther("100"))).wait(); // HighConviction
  await (await treasury.setCategoryLimit(1, ethers.parseEther("50"))).wait(); // Experimental
  await (await treasury.setCategoryLimit(2, ethers.parseEther("30"))).wait(); // Operational

  console.log("Deployment complete. Use scripts/seed.ts to initialize state.");

  // Print addresses for scripts
  console.log(JSON.stringify({
    access: await access.getAddress(),
    treasury: await treasury.getAddress(),
    governance: await governance.getAddress()
  }, null, 2));
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
