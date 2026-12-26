#if IO
    #if os(Windows)
        public import Windows_Kernel_File
        public import Thread_Completion_Stream
    #else
        public import Kernel
        public import Kernel_Event
        public import Thread_Event
        public import Thread_Event_Stream
    #endif

    extension Process {

        public struct Child: ~Copyable, Sendable {

            #if os(Windows)

                public let id: UInt32
            #else

                public let id: ISO.`9945`.Kernel.Process.ID
            #endif

            #if os(Linux)

                public let process: Kernel.Process.Descriptor
            #endif

            public let control: Control

            #if os(Windows)

                public var input: Microsoft.Windows32.Kernel.Descriptor.Writer?

                public var output: Microsoft.Windows32.Kernel.Descriptor.Reader?

                public var errors: Microsoft.Windows32.Kernel.Descriptor.Reader?
            #else

                public var input: Kernel.Descriptor.Writer?

                public var output: Kernel.Descriptor.Reader?

                public var errors: Kernel.Descriptor.Reader?

                internal let events: Kernel.Event.Actor
            #endif
        }
    }

    extension Process.Child {

        public func exited() async throws(Process.Error) {
            #if os(Windows)
                try await control.exited()
            #else
                do throws(Kernel.Event.Failure) {
                    try await events.wait(exit: id)
                } catch {
                    throw .events(error)
                }
            #endif
        }
    }
#endif
