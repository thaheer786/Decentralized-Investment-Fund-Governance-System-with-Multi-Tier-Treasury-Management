import { expect } from "chai";
import { ethers } from "hardhat";

import type { DAOAccessControl, Governance, Treasury } from "../typechain-types";

describe("CryptoVentures Governance", function () {
  let access: DAOAccessControl;
  let treasury: Treasury;
  let governance: Governance;
  let deployer: any, alice: any, bob: any, carol: any;

  beforeEach(async () => {
    [deployer, alice, bob, carol] = await ethers.getSigners();
    const Access = await ethers.getContractFactory("DAOAccessControl");
    access = await Access.deploy(deployer.address) as any;
    await access.waitForDeployment();

    const TreasuryFactory = await ethers.getContractFactory("Treasury");
    treasury = await TreasuryFactory.deploy(await access.getAddress(), ethers.ZeroAddress) as any;
    await treasury.waitForDeployment();

    const GovernanceFactory = await ethers.getContractFactory("Governance");
    governance = await GovernanceFactory.deploy(await access.getAddress(), await treasury.getAddress()) as any;
    await governance.waitForDeployment();

    // Bind treasury governance to the deployed governance
    await (await treasury.updateGovernance(await governance.getAddress())).wait();

    // Grant roles
    await (await access.grantRole(await access.PROPOSER_ROLE(), deployer.address)).wait();
    await (await access.grantRole(await access.EXECUTOR_ROLE(), deployer.address)).wait();
    await (await access.grantRole(await access.TREASURER_ROLE(), deployer.address)).wait();
    await (await access.grantRole(await access.GUARDIAN_ROLE(), deployer.address)).wait();

    // configure limits/budgets
    await (await treasury.setCategoryLimit(0, ethers.parseEther("100"))).wait();
    await (await treasury.setCategoryLimit(1, ethers.parseEther("50"))).wait();
    await (await treasury.setCategoryLimit(2, ethers.parseEther("30"))).wait();
  });

  function sqrtBigInt(n: bigint): bigint {
    if (n === 0n) return 0n;
    let x = n;
    let y = (x + 1n) >> 1n;
    while (y < x) {
      x = y;
      y = (x + n / x) >> 1n;
    }
    return x;
  }

  it("members deposit ETH and gain sqrt voting power", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("9") })).wait();
    const vp = await governance.getVotingPower(alice.address);
    const expected = sqrtBigInt(ethers.parseEther("9"));
    expect(vp).to.equal(expected);
  });

  it("delegation adds power to delegate and blocks delegator voting", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("16") })).wait();
    await (await governance.connect(bob).deposit({ value: ethers.parseEther("9") })).wait();
    await (await governance.connect(bob).setDelegate(alice.address)).wait();

    const alicePower = await governance.getVotingPower(alice.address);
    expect(alicePower).to.equal(sqrtBigInt(ethers.parseEther("25"))); // 16 + 9

    // Create a proposal and start voting
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("1"), 2, "Ops expense");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 60 * 60 * 6)).wait();

    await (await governance.connect(alice).castVote(id, 2)).wait(); // For
    await expect(governance.connect(bob).castVote(id, 2)).to.be.revertedWith("Delegated: cannot vote");
  });

  it("queue defeats when quorum or approval not met or tie", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("4") })).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("1"), 2, "Ops");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 60 * 60 * 1)).wait();
    // no votes
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    expect(await governance.getProposalState(id)).to.equal(2n); // Defeated (enum index)
  });

  it("timelock enforced and executor transfers via treasury", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("25") })).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    await (await treasury.setCategoryBudget(2, ethers.parseEther("10"))).wait();

    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("1"), 2, "Ops small");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 60 * 60 * 1)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();

    // cannot execute before timelock
    await expect(governance.execute(id)).to.be.revertedWith("Timelock not expired");

    // fast ops timelock 1 hour
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);

    const balBefore = await ethers.provider.getBalance(bob.address);
    await (await governance.execute(id)).wait();
    const balAfter = await ethers.provider.getBalance(bob.address);
    expect(balAfter - balBefore).to.equal(ethers.parseEther("1"));
    expect(await governance.getProposalState(id)).to.equal(5n); // Executed
  });

  it("guardian can cancel during timelock", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("25") })).wait();
    await (await governance.connect(deployer).deposit({ value: ethers.parseEther("50") })).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    await (await treasury.setCategoryBudget(0, ethers.parseEther("50"))).wait();

    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("5"), 0, "HighConviction");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 60 * 60 * 1)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    const st = await governance.getProposalState(id);
    console.log("State after queue:", st.toString());

    await (await access.pause()).wait();
    await (await access.unpause()).wait();

    await (await governance.cancel(id)).wait();
    expect(await governance.getProposalState(id)).to.equal(4n); // Cancelled
  });

  it("cannot vote outside the voting window and cannot double vote", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("10") })).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("1"), 1, "Experimental");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await expect(governance.connect(alice).castVote(id, 2)).to.be.revertedWith("Outside window");

    // restart another proposal to test double vote
    const tx2 = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("1"), 1, "Experimental 2");
    const rc2 = await tx2.wait();
    const id2 = (rc2!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id2, 3600)).wait();
    await (await governance.connect(alice).castVote(id2, 2)).wait();
    await expect(governance.connect(alice).castVote(id2, 2)).to.be.revertedWith("Already voted");
  });

  it("revoking delegation allows voting again", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("9") })).wait();
    await (await governance.connect(bob).deposit({ value: ethers.parseEther("4") })).wait();
    await (await governance.connect(alice).setDelegate(bob.address)).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), bob.address)).wait();
    const tx = await governance.connect(bob).createProposal(carol.address, ethers.parseEther("1"), 2, "Ops");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(bob).startVoting(id, 3600)).wait();
    // Alice cannot vote while delegated
    await expect(governance.connect(alice).castVote(id, 2)).to.be.revertedWith("Delegated: cannot vote");
    // Revoke delegation
    await (await governance.connect(alice).setDelegate(ethers.ZeroAddress)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait();
  });

  it("cannot execute twice and only executor can execute", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("20") })).wait();
    await (await treasury.setCategoryBudget(1, ethers.parseEther("5"))).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("2"), 1, "Exp grant");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    await ethers.provider.send("evm_increaseTime", [12 * 3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    // non-executor cannot execute
    await expect(governance.connect(alice).execute(id)).to.be.revertedWith("Not executor");
    await (await governance.execute(id)).wait();
    await expect(governance.execute(id)).to.be.revertedWith("Not queued");
  });

  it("insufficient category budget fails gracefully", async () => {
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("10") })).wait();
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    const tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("3"), 2, "Ops too big");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await expect(governance.execute(id)).to.be.revertedWith("Insufficient category budget");
  });

  it("low-stake accounts cannot create proposals", async () => {
    await (await access.grantRole(await access.PROPOSER_ROLE(), carol.address)).wait();
    await expect(
      governance.connect(carol).createProposal(bob.address, ethers.parseEther("1"), 2, "Spam")
    ).to.be.revertedWith("Stake too small to propose");
  });

  it("tie results are defeated", async () => {
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("16") })).wait();
    await (await governance.connect(bob).deposit({ value: ethers.parseEther("16") })).wait();
    const tx = await governance.connect(alice).createProposal(carol.address, ethers.parseEther("1"), 1, "Tie test");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait(); // For
    await (await governance.connect(bob).castVote(id, 1)).wait(); // Against
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    expect(await governance.getProposalState(id)).to.equal(2n);
  });

  it("varying thresholds and timelocks by type", async () => {
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("25") })).wait();
    // Experimental: approval 50%, timelock 12h
    let tx = await governance.connect(alice).createProposal(bob.address, ethers.parseEther("1"), 1, "Exp timing");
    let rc = await tx.wait();
    let id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    await (await governance.connect(alice).castVote(id, 2)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    const expEta = (await (governance as any).proposals(id)).executeEta;
    const expQueueTime = (await (governance as any).proposals(id)).queueTime;
    expect(expEta - expQueueTime).to.equal(12 * 3600);

    // HighConviction: approval 60%, timelock 2 days; defeat if <60% approval
    tx = await governance.connect(alice).createProposal(carol.address, ethers.parseEther("1"), 0, "High threshold");
    rc = await tx.wait();
    id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    // cast only abstain to fail approval
    await (await governance.connect(alice).castVote(id, 0)).wait();
    await ethers.provider.send("evm_increaseTime", [3600 + 1]);
    await ethers.provider.send("evm_mine", []);
    await (await governance.connect(alice).queue(id)).wait();
    expect(await governance.getProposalState(id)).to.equal(2n);
  });

  it("whale cap limits a single voter", async () => {
    await (await access.grantRole(await access.PROPOSER_ROLE(), alice.address)).wait();
    // small voter and one whale
    await (await governance.connect(bob).deposit({ value: ethers.parseEther("1") })).wait();
    await (await governance.connect(alice).deposit({ value: ethers.parseEther("100") })).wait();
    const snapshotBefore = await (governance as any).globalVotingPowerSum();
    const tx = await governance.connect(alice).createProposal(carol.address, ethers.parseEther("1"), 0, "Whale cap");
    const rc = await tx.wait();
    const id = (rc!.logs.find(l => (l as any).fragment?.name === "ProposalCreated") as any).args.id;
    await (await governance.connect(alice).startVoting(id, 3600)).wait();
    const proposal = await (governance as any).proposals(id);
    const capBps = await (governance as any).maxPowerShareBps(proposal.pType);
    const cap = (proposal.quorumPowerSnapshot * capBps + 9999n) / 10000n;
    const vpAlice = await governance.getVotingPower(alice.address);
    await (await governance.connect(alice).castVote(id, 2)).wait();
    const updated = await (governance as any).proposals(id);
    expect(updated.forVotes).to.equal(vpAlice > cap ? cap : vpAlice);
  });
});
