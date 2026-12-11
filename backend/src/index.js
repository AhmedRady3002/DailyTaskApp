import { createApp } from './app.js';

export default {
  async fetch(request, env) {
    const handler = createApp(env.DB);
    return handler(request, env);
  },
};
