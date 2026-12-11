import { createAuthRepository } from './repositories/authRepository.js';
import { createTaskRepository } from './repositories/taskRepository.js';
import { createAuthService } from './services/authService.js';
import { createTaskService } from './services/taskService.js';
import { createTaskRouter } from './routes/taskRouter.js';

/**
 * Builds the task and auth router wired to a D1-compatible database handle.
 */
export function createApp(db, options = {}) {
  const repository = createTaskRepository(db);
  const authRepository = createAuthRepository(db);
  const service = createTaskService({
    repository,
    clock: options.clock,
    idGenerator: options.idGenerator,
  });
  const authService = createAuthService({
    authRepository,
    clock: options.clock,
    idGenerator: options.idGenerator,
  });
  return createTaskRouter(service, authService);
}
