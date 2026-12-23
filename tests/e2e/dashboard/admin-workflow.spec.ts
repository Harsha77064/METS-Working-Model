import { expect, test } from '@playwright/test'

// Signs in as an admin and opens each sidebar page.
// Set E2E_ADMIN_LOGIN and E2E_ADMIN_PASSWORD to an admin account on the running backend.
const login = process.env.E2E_ADMIN_LOGIN
const password = process.env.E2E_ADMIN_PASSWORD

test.skip(!login || !password, 'Set E2E_ADMIN_LOGIN and E2E_ADMIN_PASSWORD to run the admin workflow')

const sidebarPages = ['Dashboard', 'Employees', 'Teams & Territories', 'Attendance & Leave', 'Live Tracking', 'Field Visits',
  'Targets', 'Performance', 'Salary & Incentives', 'Payroll', 'Reports', 'Notifications', 'Audit Logs', 'Settings']

test('admin can sign in and open every sidebar page', async ({ page }) => {
  await page.goto('/')
  await page.getByLabel('Work email or employee ID').fill(login!)
  await page.getByLabel('Password').fill(password!)
  await page.getByRole('button', { name: 'Sign in' }).click()
  const nav = page.locator('nav.nav')
  await expect(nav).toBeVisible()
  for (const name of sidebarPages) {
    // Match the start of the label: some items carry a count badge.
    await nav.getByRole('button', { name: new RegExp(`^${name}`) }).click()
    await expect(page.locator('.page-content')).toBeVisible()
  }
  await page.getByRole('button', { name: 'Log out' }).last().click()
  await expect(page.getByRole('heading', { name: 'Sign in' })).toBeVisible()
})
