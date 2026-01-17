import { ethers } from "hardhat";

async function main() {
  const [deployer, alice, bob, carol] = await ethers.getSigners();
  console.log("Seeding with deployer:", deployer.address);

  const accessAddr = process.env.ACCESS_ADDRESS;
  const treasuryAddr = process.env.TREASURY_ADDRESS;
  const governanceAddr = process.env.GOVERNANCE_ADDRESS;
  if (!accessAddr || !treasuryAddr || !governanceAddr) {
    console.log("Please set ACCESS_ADDRESS, TREASURY_ADDRESS, GOVERNANCE_ADDRESS in .env for seeding.");
    return;
  }

  const Governance = await ethers.getContractFactory("Governance");
  const Treasury = await ethers.getContractFactory("Treasury");
  const access = await (await ethers.getContractFactory("DAOAccessControl")).attach(accessAddr);
  const governance = Governance.attach(governanceAddr);
  const treasury = Treasury.attach(treasuryAddr);

  // Fund members and deposit stakes
  await (await governance.connect(alice).deposit({ value: ethers.parseEther("20") })).wait();
  await (await governance.connect(bob).deposit({ value: ethers.parseEther("10") })).wait();
  await (await governance.connect(carol).deposit({ value: ethers.parseEther("5") })).wait();

  // Set category budgets using treasurer role
  await (await treasury.setCategoryBudget(0, ethers.parseEther("60"))).wait();
  await (await treasury.setCategoryBudget(1, ethers.parseEther("40"))).wait();
  await (await treasury.setCategoryBudget(2, ethers.parseEther("25"))).wait();

  // Create a sample operational small expense proposal by Alice
  await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
  await (await access.grantRole(await access.EXECUTOR_ROLE(), deployer.address)).wait();

  const tx = await governance.connect(alice).createProposal(
    bob.address,
    ethers.parseEther("1"),
    2,
    "Pay for cloud services"
  );
  const rc = await tx.wait();
  const event = rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any;
  const id = event?.args?.id ?? 0n;
  console.log("Created proposal id:", id.toString());

  await (await governance.connect(alice).startVoting(id, 60 * 60 * 6)).wait(); // 6 hours
  await (await governance.connect(alice).castVote(id, 2)).wait(); // For
  await (await governance.connect(bob).castVote(id, 0)).wait(); // Abstain

  console.log("Seed complete.");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
