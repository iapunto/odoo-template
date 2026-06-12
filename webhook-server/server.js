const express = require("express");
const crypto = require("crypto");
const { execFile } = require("child_process");

const app = express();
const PORT = process.env.WEBHOOK_PORT || 3000;
const WEBHOOK_SECRET = process.env.WEBHOOK_SECRET;
const PROJECT_DIR = process.env.WEBHOOK_PROJECT_DIR || process.cwd();
const DEPLOY_SCRIPT = process.env.WEBHOOK_DEPLOY_SCRIPT || "./scripts/redeploy.sh";
const CURRENT_ENVIRONMENT = process.env.AMBIENTE || process.env.WEBHOOK_ENVIRONMENT || "dev";
const DEPLOY_BRANCH =
  process.env.WEBHOOK_DEPLOY_BRANCH || process.env.ADDONS_BRANCH || CURRENT_ENVIRONMENT;

if (!WEBHOOK_SECRET) {
  console.error("WEBHOOK_SECRET is required");
  process.exit(1);
}

app.use(
  express.json({
    verify: (req, _res, buf) => {
      req.rawBody = buf;
    },
  }),
);

function verifyGitHubSignature(rawBody, signature) {
  if (!signature || !rawBody) return false;

  const digest =
    "sha256=" + crypto.createHmac("sha256", WEBHOOK_SECRET).update(rawBody).digest("hex");
  const signatureBuffer = Buffer.from(signature);
  const digestBuffer = Buffer.from(digest);

  if (signatureBuffer.length !== digestBuffer.length) return false;
  return crypto.timingSafeEqual(signatureBuffer, digestBuffer);
}

function shouldDeployBranch(branch) {
  return branch === DEPLOY_BRANCH;
}

function executeDeploy(environment, repository, branch) {
  console.log(`Starting deploy. environment=${environment} repository=${repository} branch=${branch}`);

  execFile("bash", [DEPLOY_SCRIPT, environment], { cwd: PROJECT_DIR }, (error, stdout, stderr) => {
    if (error) {
      console.error(`Deploy failed: ${error.message}`);
      if (stdout) console.error(`Deploy stdout: ${stdout}`);
      if (stderr) console.error(`Deploy stderr: ${stderr}`);
      return;
    }
    if (stderr) console.error(`Deploy stderr: ${stderr}`);
    console.log(`Deploy completed. environment=${environment}`);
    console.log(`Deploy stdout: ${stdout}`);
  });
}

app.post("/webhook", (req, res) => {
  const signature = req.headers["x-hub-signature-256"];

  if (!verifyGitHubSignature(req.rawBody, signature)) {
    console.error("Invalid webhook signature");
    return res.status(401).send("Invalid signature");
  }

  const event = req.headers["x-github-event"];
  console.log(`Event received: ${event}`);

  if (event !== "push") {
    return res.status(200).send("Event not processed");
  }

  const payload = req.body;
  const repository = payload.repository?.name || "unknown";
  const branch = payload.ref?.replace("refs/heads/", "");

  console.log(`Repository=${repository} branch=${branch}`);

  if (!shouldDeployBranch(branch)) {
    console.log(`Branch '${branch}' ignored. Expected '${DEPLOY_BRANCH}'.`);
    return res.status(200).send("Branch not configured for auto-deploy");
  }

  executeDeploy(CURRENT_ENVIRONMENT, repository, branch);
  return res.status(200).send(`Deploy triggered for ${CURRENT_ENVIRONMENT}`);
});

app.get("/health", (_req, res) => {
  res.status(200).json({
    status: "ok",
    environment: CURRENT_ENVIRONMENT,
    deployBranch: DEPLOY_BRANCH,
    projectDir: PROJECT_DIR,
  });
});

app.listen(PORT, () => {
  console.log(`Webhook server listening on port ${PORT}`);
  console.log(`Environment: ${CURRENT_ENVIRONMENT}`);
  console.log(`Deploy branch: ${DEPLOY_BRANCH}`);
  console.log(`Project dir: ${PROJECT_DIR}`);
});
