import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(here, '../../..');
const baseUrl = (process.env.QA_BASE_URL || 'http://127.0.0.1:3000').replace(/\/$/, '');
const email = process.env.QA_ADMIN_EMAIL;
const password = process.env.QA_ADMIN_PASSWORD;
if (!email || !password) {
  throw new Error('QA_ADMIN_EMAIL and QA_ADMIN_PASSWORD must be set');
}

const screenshotsDir = path.join(repoRoot, 'audits', 'screenshots');
fs.mkdirSync(screenshotsDir, { recursive: true });
const reportPath = path.join(repoRoot, 'audits', 'browser-journey.json');
const report = {
  generatedAt: new Date().toISOString(),
  baseUrl,
  viewports: [],
  steps: [],
  links: {},
  checks: {},
  consoleErrors: [],
};

const primaryPages = [
  { name: 'dashboard', path: '/', heading: 'Dashboard' },
  { name: 'crm', path: '/crm', heading: 'CRM' },
  { name: 'inventory', path: '/inventory', heading: 'Inventory' },
  { name: 'projects', path: '/projects', heading: 'Projects' },
  { name: 'search', path: '/search', heading: 'Global Search' },
];

const browser = await chromium.launch();
try {
  const browserContext = await browser.newContext({
    viewport: { width: 1280, height: 800 },
  });
  const page = await browserContext.newPage();
  page.on('console', (msg) => {
    if (msg.type() === 'error') report.consoleErrors.push(msg.text());
  });
  page.on('pageerror', (err) => report.consoleErrors.push(`pageerror: ${err.message}`));

  const shot = async (viewportLabel, name, extra = {}) => {
    const filename = `${viewportLabel}-${name}.png`;
    await page.screenshot({ path: path.join(screenshotsDir, filename), fullPage: true });
    const step = {
      viewport: viewportLabel,
      page: name,
      url: page.url().replace(baseUrl, '') || '/',
      screenshot: `audits/screenshots/${filename}`,
      ...extra,
    };
    report.viewports.push({ viewport: viewportLabel, page: name, screenshot: `audits/screenshots/${filename}` });
    report.steps.push(step);
  };

  await page.goto(`${baseUrl}/`, { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('input[type="email"]', { timeout: 15000 });
  await shot('desktop', 'login');

  // AC-2: invalid credentials must be rejected, clear no token, and keep the user signed out.
  // The shared axios interceptor redirects to /login on 401, which reloads the page.
  await page.fill('input[type="email"]', email);
  await page.fill('input[type="password"]', 'definitely-wrong-password');
  const [invalidResponse] = await Promise.all([
    page.waitForResponse(
      (response) => response.url().includes('/api/v1/auth/login') && response.request().method() === 'POST',
      { timeout: 15000 }
    ),
    page.click('button[type="submit"]'),
  ]);
  const invalidError = page.getByText(/Invalid credentials|Account disabled|Authentication failed/i);
  await invalidError.waitFor({ timeout: 15000 }).catch(() => {});
  const tokenAfterInvalid = await page.evaluate(() => localStorage.getItem('token'));
  report.checks.invalidLoginStatus = invalidResponse.status();
  report.checks.invalidLoginErrorVisible = await invalidError.isVisible().catch(() => false);
  report.checks.invalidLoginRejected =
    invalidResponse.status() === 401 &&
    tokenAfterInvalid === null &&
    report.checks.invalidLoginErrorVisible;

  // AC-1: valid superadmin login.
  await page.fill('input[type="email"]', email);
  await page.fill('input[type="password"]', password);
  await page.click('button[type="submit"]');
  await page.waitForSelector('h1:has-text("Dashboard")', { timeout: 20000 });
  await page.waitForSelector('nav[aria-label="Main menu"]', { timeout: 10000 });
  report.checks.validLogin = (await page.evaluate(() => Boolean(localStorage.getItem('token')))) === true;
  await shot('desktop', 'dashboard', { httpStatus: 200 });

  const navHrefs = await page.locator('nav[aria-label="Main menu"] a').evaluateAll((links) =>
    links.map((link) => link.getAttribute('href')).filter((href) => href && href.startsWith('/'))
  );
  const dashboardHrefs = await page.locator('main a[href^="/"]').evaluateAll((links) =>
    links.map((link) => link.getAttribute('href')).filter((href) => href && href.startsWith('/'))
  );
  const internalHrefs = [...new Set([...navHrefs, ...dashboardHrefs])].sort();

  // AC-4 + AC-7 desktop primary journey and search.
  for (const item of primaryPages) {
    const response = await page.goto(`${baseUrl}${item.path}`, { waitUntil: 'domcontentloaded' });
    if (!response || response.status() !== 200) {
      throw new Error(`${item.path} returned HTTP ${response ? response.status() : 'no response'}`);
    }
    await page.waitForSelector(`h1:has-text("${item.heading}")`, { timeout: 15000 });
    if (item.name === 'search') {
      await page.fill('input[type="text"]', 'admin');
      await page
        .waitForFunction(() => /No results found|\d+ results?\b/.test(document.body.innerText), null, {
          timeout: 10000,
        })
        .catch(() => {});
      const bodyText = await page.locator('body').innerText();
      report.checks.searchExposesResultsOrEmpty = /No results found|\d+ results?\b/i.test(bodyText);
    }
    await shot('desktop', item.name, { httpStatus: response.status() });
  }

  // AC-6: crawl every internal link found in the shell/dashboard.
  const brokenLinks = [];
  for (const href of internalHrefs) {
    const response = await page.request.get(`${baseUrl}${href}`);
    report.links[href] = response.status();
    if (response.status() !== 200) brokenLinks.push({ href, status: response.status() });
  }
  report.checks.internalLinks200 = brokenLinks.length === 0;
  report.checks.brokenLinks = brokenLinks;
  report.checks.internalLinkCount = internalHrefs.length;

  // AC-12: unknown route falls back to the dashboard, not a 404 or blank page.
  const unknownResponse = await page.goto(`${baseUrl}/not-a-real-route`, { waitUntil: 'domcontentloaded' });
  report.checks.unknownRouteStatus = unknownResponse ? unknownResponse.status() : null;
  await page
    .waitForFunction(() => window.location.pathname === '/', null, { timeout: 5000 })
    .catch(() => {});
  report.checks.unknownRouteRedirectsHome = new URL(page.url()).pathname === '/';
  await page.waitForSelector('h1:has-text("Dashboard")', { timeout: 10000 });

  // AC-5: mobile journey at 390px.
  const mobileContext = await browser.newContext({
    viewport: { width: 390, height: 844 },
    deviceScaleFactor: 2,
    isMobile: true,
  });
  const mobilePage = await mobileContext.newPage();
  mobilePage.on('console', (msg) => {
    if (msg.type() === 'error') report.consoleErrors.push(`mobile: ${msg.text()}`);
  });
  mobilePage.on('pageerror', (err) => report.consoleErrors.push(`mobile pageerror: ${err.message}`));

  const mobileShot = async (name, extra = {}) => {
    const filename = `mobile-${name}.png`;
    await mobilePage.screenshot({ path: path.join(screenshotsDir, filename), fullPage: true });
    report.viewports.push({ viewport: 'mobile', page: name, screenshot: `audits/screenshots/${filename}` });
    report.steps.push({
      viewport: 'mobile',
      page: name,
      url: mobilePage.url().replace(baseUrl, '') || '/',
      screenshot: `audits/screenshots/${filename}`,
      ...extra,
    });
  };

  await mobilePage.goto(`${baseUrl}/login`, { waitUntil: 'domcontentloaded' });
  await mobilePage.waitForSelector('input[type="email"]', { timeout: 15000 });
  await mobileShot('login');
  await mobilePage.fill('input[type="email"]', email);
  await mobilePage.fill('input[type="password"]', password);
  await mobilePage.click('button[type="submit"]');
  await mobilePage.waitForSelector('h1:has-text("Dashboard")', { timeout: 20000 });
  await mobilePage.waitForSelector('button[aria-label="Open navigation menu"]', { timeout: 10000 });
  await mobilePage.click('button[aria-label="Open navigation menu"]');
  await mobilePage
    .waitForFunction(
      () => {
        const drawer = document.querySelector('aside#primary-navigation');
        return drawer !== null && drawer.getBoundingClientRect().left >= 0;
      },
      null,
      { timeout: 5000 }
    )
    .catch(() => {});
  report.checks.mobileNavOpens = await mobilePage
    .locator('aside#primary-navigation')
    .evaluate((el) => el.getBoundingClientRect().left >= 0);
  await mobileShot('dashboard-nav-open');
  await mobilePage.click('button[aria-label="Dismiss navigation drawer"]');
  await mobilePage
    .waitForFunction(
      () => {
        const drawer = document.querySelector('aside#primary-navigation');
        const toggle = document.querySelector('button[aria-label="Open navigation menu"]');
        return (
          drawer !== null &&
          drawer.getBoundingClientRect().right <= 0 &&
          toggle?.getAttribute('aria-expanded') === 'false'
        );
      },
      null,
      { timeout: 5000 }
    )
    .catch(() => {});
  report.checks.mobileNavCloses = await mobilePage.evaluate(() => {
    const drawer = document.querySelector('aside#primary-navigation');
    const toggle = document.querySelector('button[aria-label="Open navigation menu"]');
    return (
      drawer !== null &&
      drawer.getBoundingClientRect().right <= 0 &&
      toggle?.getAttribute('aria-expanded') === 'false'
    );
  });
  await mobileShot('dashboard-nav-closed');

  for (const item of primaryPages) {
    const response = await mobilePage.goto(`${baseUrl}${item.path}`, { waitUntil: 'domcontentloaded' });
    if (!response || response.status() !== 200) {
      throw new Error(`mobile ${item.path} returned HTTP ${response ? response.status() : 'no response'}`);
    }
    await mobilePage.waitForSelector(`h1:has-text("${item.heading}")`, { timeout: 15000 });
    await mobileShot(item.name, { httpStatus: response.status() });
  }
  const overflow = await mobilePage.evaluate(
    () => document.documentElement.scrollWidth > window.innerWidth + 1
  );
  report.checks.mobileNoHorizontalOverflow = !overflow;
  await mobileContext.close();

  // AC-3: a non-admin user must be redirected away from admin-only routes.
  const nonAdminContext = await browser.newContext({
    viewport: { width: 1280, height: 800 },
  });
  const nonAdminPage = await nonAdminContext.newPage();
  const nonAdminEmail = `qa-user-${Date.now()}@example.com`;
  const nonAdminPassword = 'qa-non-admin-password-123';
  const registerResponse = await nonAdminPage.request.post(`${baseUrl}/api/v1/auth/register`, {
    data: { email: nonAdminEmail, password: nonAdminPassword, full_name: 'QA Non Admin' },
  });
  report.checks.nonAdminRegistered = registerResponse.ok();
  if (registerResponse.ok()) {
    await nonAdminPage.goto(`${baseUrl}/login`, { waitUntil: 'domcontentloaded' });
    await nonAdminPage.waitForSelector('input[type="email"]', { timeout: 15000 });
    await nonAdminPage.fill('input[type="email"]', nonAdminEmail);
    await nonAdminPage.fill('input[type="password"]', nonAdminPassword);
    await nonAdminPage.click('button[type="submit"]');
    await nonAdminPage.waitForSelector('h1:has-text("Dashboard")', { timeout: 20000 });
    await nonAdminPage.goto(`${baseUrl}/settings`, { waitUntil: 'domcontentloaded' });
    await nonAdminPage
      .waitForFunction(() => window.location.pathname === '/', null, { timeout: 10000 })
      .catch(() => {});
    report.checks.nonAdminRedirectedFromSettings =
      new URL(nonAdminPage.url()).pathname === '/' &&
      (await nonAdminPage.locator('h1:has-text("Dashboard")').count()) > 0;
    await nonAdminPage.screenshot({
      path: path.join(screenshotsDir, 'desktop-non-admin-redirect.png'),
      fullPage: true,
    });
  } else {
    report.checks.nonAdminRedirectedFromSettings = false;
  }
  await nonAdminContext.close();

  await browserContext.close();
} finally {
  await browser.close();
}

report.checks.allPrimaryPagesLoaded = Object.keys(report.links).length > 0;
fs.writeFileSync(reportPath, `${JSON.stringify(report, null, 2)}\n`);

const failures = [];
if (!report.checks.invalidLoginRejected) failures.push('invalid credentials were accepted, stored a token, or showed no error');
if (!report.checks.nonAdminRedirectedFromSettings) failures.push('non-admin user was not redirected away from /settings');
if (!report.checks.validLogin) failures.push('valid login did not store a token');
if (!report.checks.internalLinks200) failures.push(`broken internal links: ${JSON.stringify(report.checks.brokenLinks)}`);
if (!report.checks.searchExposesResultsOrEmpty) failures.push('search did not show results or empty state');
if (!report.checks.mobileNavOpens) failures.push('mobile navigation did not open');
if (!report.checks.mobileNavCloses) failures.push('mobile navigation did not close after dismissal');
if (!report.checks.mobileNoHorizontalOverflow) failures.push('mobile page has horizontal overflow');
if (!report.checks.unknownRouteRedirectsHome) failures.push('unknown route did not redirect home');

console.log(JSON.stringify({ summary: report.checks, screenshots: report.viewports.length, failures }, null, 2));
if (failures.length) {
  console.error(`Browser QA failed: ${failures.join('; ')}`);
  process.exit(1);
}
