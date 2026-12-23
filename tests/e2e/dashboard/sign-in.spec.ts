import { expect, test } from '@playwright/test'

test('shows the admin sign-in form', async ({ page }) => {
  await page.goto('/')
  await expect(page.getByRole('heading', { name: 'Sign in' })).toBeVisible()
  await expect(page.getByLabel('Work email or employee ID')).toBeVisible()
  await expect(page.getByLabel('Password')).toBeVisible()
})

test('rejects a wrong password', async ({ page }) => {
  await page.goto('/')
  await page.getByLabel('Work email or employee ID').fill('nobody@mets.local')
  await page.getByLabel('Password').fill('not-the-password')
  await page.getByRole('button', { name: 'Sign in' }).click()
  await expect(page.getByRole('alert')).toBeVisible()
})
