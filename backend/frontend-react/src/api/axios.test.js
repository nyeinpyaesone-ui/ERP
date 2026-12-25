import axios from 'axios'
import { afterEach, expect, it, vi } from 'vitest'
import { installInterceptors } from './axios'

afterEach(() => {
  vi.unstubAllEnvs()
  localStorage.clear()
})

it.each([
  ['', '/api/v1'],
  ['https://example.invalid/custom/api', 'https://example.invalid/custom/api'],
])('uses the expected API base for configuration %s', async (configured, expected) => {
  vi.resetModules()
  vi.stubEnv('VITE_API_URL', configured)
  const { default: api } = await import('./axios')
  expect(api.defaults.baseURL).toBe(expected)
})

function createTestApi(pathname) {
  const location = { pathname, assign: vi.fn() }
  const api = installInterceptors(axios.create({ baseURL: '/api/v1' }), { location })
  return { api, location }
}

function rejectedRequest(status) {
  return async (config) => {
    const error = new Error(`Request failed with status code ${status}`)
    error.config = config
    error.response = { status, data: {} }
    throw error
  }
}

it('keeps the session and stays on the form for a failed auth request', async () => {
  localStorage.setItem('token', 'existing-token')
  const { api, location } = createTestApi('/login')

  await expect(
    api.post('/auth/login', new URLSearchParams({ username: 'a', password: 'b' }), { adapter: rejectedRequest(401) }),
  ).rejects.toThrow('401')
  expect(localStorage.getItem('token')).toBe('existing-token')
  expect(location.assign).not.toHaveBeenCalled()
})

it('does not redirect for a failed auth request outside the login page', async () => {
  localStorage.setItem('token', 'existing-token')
  const { api, location } = createTestApi('/')

  await expect(api.post('/auth/register', {}, { adapter: rejectedRequest(401) })).rejects.toThrow('401')
  expect(localStorage.getItem('token')).toBe('existing-token')
  expect(location.assign).not.toHaveBeenCalled()
})

it('clears the token and redirects to login for a protected endpoint 401', async () => {
  localStorage.setItem('token', 'expired-token')
  const { api, location } = createTestApi('/crm')

  await expect(api.get('/crm/contacts', { adapter: rejectedRequest(401) })).rejects.toThrow('401')
  expect(localStorage.getItem('token')).toBeNull()
  expect(location.assign).toHaveBeenCalledWith('/login')
})

it('leaves the session alone on a non-401 error', async () => {
  localStorage.setItem('token', 'valid-token')
  const { api, location } = createTestApi('/crm')

  await expect(api.get('/crm/contacts', { adapter: rejectedRequest(500) })).rejects.toThrow('500')
  expect(localStorage.getItem('token')).toBe('valid-token')
  expect(location.assign).not.toHaveBeenCalled()
})
