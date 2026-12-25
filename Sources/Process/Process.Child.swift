#if IO && !os(Windows)
    public import Kernel
    public import Kernel_Event
    public import Thread_Event
    public import Thread_Event_Stream

    extension Process {

        public struct Child: ~Copyable, Sendable {

            public let id: ISO.`9945`.Kernel.Process.ID

            #if os(Linux)

                public let process: Kernel.Process.Descriptor
            #endif

            public let control: Control

            public var input: Kernel.Descriptor.Writer?

            public var output: Kernel.Descriptor.Reader?

            public var errors: Kernel.Descriptor.Reader?

            internal let events: Kernel.Event.Actor
        }
    }

    extension Process.Child {

        public func exited() async throws(Process.Error) {
            do throws(Kernel.Event.Failure) {
                try await events.wait(exit: id)
            } catch {
                throw .events(error)
            }
        }
    }
#endif

#if IO && os(Windows)
    public import Windows_Kernel_File
    public import Thread_Completion_Stream

    extension Process {

        public struct Child: ~Copyable, Sendable {

            public let id: UInt32

            public let control: Control

            public var input: Microsoft.Windows32.Kernel.Descriptor.Writer?

            public var output: Microsoft.Windows32.Kernel.Descriptor.Reader?

            public var errors: Microsoft.Windows32.Kernel.Descriptor.Reader?
        }
    }

    extension Process.Child {

        public func exited() async throws(Process.Error) {
            try await control.exited()
        }
    }
#endif
