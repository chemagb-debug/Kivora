export class ApiError extends Error {
  constructor(public status: number, public code: string, message: string) {
    super(message);
  }
}
export const notFound = (what = 'Recurso') => new ApiError(404, 'not_found', `${what} no encontrado`);
export const forbidden = (msg = 'No tienes permiso') => new ApiError(403, 'forbidden', msg);
export const badRequest = (msg: string, code = 'bad_request') => new ApiError(400, code, msg);
export const conflict = (msg: string, code = 'conflict') => new ApiError(409, code, msg);
