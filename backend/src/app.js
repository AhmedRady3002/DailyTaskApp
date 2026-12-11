import { createTaskRepository } from './repositories/taskRepository.js';
import { createTaskService } from './services/taskService.js';
import { createTaskRouter } from './routes/taskRouter.js';

/**
 * Builds the task router wired to a D1-compatible database handle.
 */
export function createApp(db, options = {}) {
  const repository = createTaskRepository(db);
  const service = createTaskService({
    repository,
    clock: options.clock,
    idGenerator: options.idGenerator,
  });
  return createTaskRouter(service);
}
