import axios from 'axios';

// Auth endpoints return 401 for bad credentials or expired refresh tokens;
// those responses belong to the calling form and must not trigger a full-page
// redirect (which would wipe the visible error message).
const AUTH_ENDPOINT = /\/auth\/(?:login|register|refresh)(?:\?|$)/;

export function installInterceptors(
  instance,
  { storage = window.localStorage, location = window.location } = {},
) {
  instance.interceptors.request.use((config) => {
    const token = storage.getItem('token');
    if (token) {
      config.headers.Authorization = `Bearer ${token}`;
    }
    return config;
  });

  instance.interceptors.response.use(
    (response) => response,
    (error) => {
      const url = error.config?.url || '';
      if (
        error.response?.status === 401 &&
        !AUTH_ENDPOINT.test(url) &&
        location?.pathname !== '/login'
      ) {
        storage.removeItem('token');
        location?.assign('/login');
      }
      return Promise.reject(error);
    },
  );

  return instance;
}

const api = installInterceptors(
  axios.create({
    baseURL: import.meta.env.VITE_API_URL || '/api/v1',
    headers: {
      'Content-Type': 'application/json',
    },
  }),
);

export default api;
