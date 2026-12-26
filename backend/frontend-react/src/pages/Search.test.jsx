import { render, screen } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { expect, it, vi } from 'vitest'
import { useSearch } from '../hooks/useSearch'
import Search from './Search'

vi.mock('../hooks/useSearch', () => ({ useSearch: vi.fn() }))

function searchState(overrides = {}) {
  return {
    query: 'acme',
    setQuery: vi.fn(),
    results: [],
    total: 0,
    facets: {},
    loading: false,
    error: null,
    search: vi.fn(),
    clearSearch: vi.fn(),
    ...overrides,
  }
}

it('renders the API result shape with a click-through link to the owning module', () => {
  useSearch.mockReturnValue(searchState({
    results: [
      {
        id: 1,
        entity_type: 'contact',
        entity_id: 42,
        title: 'Acme Primary Contact',
        content_preview: 'Primary billing contact',
        metadata: { email: 'billing@acme.example' },
        tags: [],
        updated_at: null,
      },
      {
        id: 2,
        entity_type: 'product',
        entity_id: 7,
        title: 'Widget',
        content_preview: 'Warehouse item',
        metadata: {},
        tags: [],
        updated_at: null,
      },
    ],
    total: 2,
  }))

  render(
    <MemoryRouter>
      <Search />
    </MemoryRouter>,
  )

  expect(screen.getByText('Acme Primary Contact')).toBeInTheDocument()
  expect(screen.getByText('Primary billing contact')).toBeInTheDocument()
  expect(screen.getByText('email: billing@acme.example')).toBeInTheDocument()
  expect(screen.getByText('contact')).toBeInTheDocument()
  expect(screen.getByRole('link', { name: /Open Acme Primary Contact in \/crm/ })).toHaveAttribute('href', '/crm')
  expect(screen.getByRole('link', { name: /Open Widget in \/inventory/ })).toHaveAttribute('href', '/inventory')
  expect(screen.queryByText('Untitled')).not.toBeInTheDocument()
  expect(screen.queryByText('No description')).not.toBeInTheDocument()
})

it('offers only indexed entity types in the filter', () => {
  useSearch.mockReturnValue(searchState())

  render(
    <MemoryRouter>
      <Search />
    </MemoryRouter>,
  )

  const values = Array.from(screen.getByRole('combobox').options).map((option) => option.value)
  expect(values).toEqual(['all', 'contact', 'company', 'product', 'employee', 'document'])
})
