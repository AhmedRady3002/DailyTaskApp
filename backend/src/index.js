import { createTaskRepository } from './repositories/taskRepository.js';
import { createTaskService } from './services/taskService.js';
import { createTaskRouter } from './routes/taskRouter.js';

export function createApp(db, options = {}) {
  const repository = createTaskRepository(db);
  const service = createTaskService({
    repository,
    clock: options.clock,
    idGenerator: options.idGenerator,
  });
  return createTaskRouter(service);
}

export default {
  async fetch(request, env) {
    const handler = createApp(env.DB);
    return handler(request, env);
  },
};
