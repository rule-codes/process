#if IO && os(Windows)
    internal import Cardinal
    internal import Thread_Completion
    internal import Windows_Kernel_File

    extension Process.Spawn {

        private static let _actor: Result<Kernel.Completion.Actor, Kernel.Completion.Error> = {
            do throws(Kernel.Completion.Error) {
                let port: Kernel.Completion = try Kernel.Completion.port(capacity: 4096)
                return .success(Kernel.Completion.Actor(kernel: consume port))
            } catch {
                return .failure(error)
            }
        }()

        internal static func _completion() throws(Process.Error) -> Kernel.Completion.Actor {
            do throws(Kernel.Completion.Error) {
                return try _actor.get()
            } catch {
                throw .completion(.kernel(error))
            }
        }
    }
#endif
