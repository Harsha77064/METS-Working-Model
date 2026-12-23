import { defineConfig, devices } from '@playwright/test'

// End-to-end tests, one folder per app. Start the backend first (port 8000);
// Playwright starts the dashboard itself.
export default defineConfig({
  testDir: '.',
  timeout: 30_000,
  reporter: [['list'], ['html', { open: 'never', outputFolder: '../../playwright-report' }]],
  outputDir: '../../test-results',
  use: { baseURL: process.env.E2E_DASHBOARD_URL ?? 'http://localhost:5173', trace: 'retain-on-failure' },
  projects: [
    // Uses the Chrome already installed on the PC, so no browser download is needed.
    { name: 'dashboard', testDir: './dashboard', use: { ...devices['Desktop Chrome'], channel: 'chrome' } },
  ],
  webServer: {
    command: 'npm run dev -w @mets/dashboard',
    cwd: '../..',
    url: 'http://localhost:5173',
    reuseExistingServer: true,
  },
})
