// hs.task JavaScript enhancements
// Provides a modern async/await API for running external processes

"use strict";

namespace hs.task {
    /** Receives a task's output as it arrives; `stream` is "stdout" or "stderr". */
    export type StreamCallback = (stream: string, data: string) => void;
    /** Called once a task has ended, with its exit code and the reason it ended (e.g. "exit"). */
    export type TerminationCallback = (exitCode: number, exitReason: string) => void;

    /** The result a task's promise resolves (exit code 0) or rejects (otherwise) with. */
    export interface TaskResult {
        /** The process's exit code */
        exitCode: number;
        /** Everything the process wrote to stdout */
        stdout: string;
        /** Everything the process wrote to stderr */
        stderr: string;
        /** Why the process ended (e.g. "exit") */
        reason: string;
    }

    /** Options for {@link runAsync} and {@link shell}. */
    export interface TaskOptions {
        /** Environment variables */
        environment?: Record<string, string> | null;
        /** Working directory */
        workingDirectory?: string | null;
        /** Callback for streaming output: (stream, data) => {} */
        onOutput?: StreamCallback | null;
    }

    /** A task specification for {@link parallel} and {@link sequence}. */
    export interface TaskSpec {
        /** Full path to the executable */
        path?: string;
        /** Alias for path */
        launchPath?: string;
        /** Array of arguments */
        args?: string[];
        /** Options, as for runAsync() */
        options?: TaskOptions;
    }

    /**
     * Create and run a task asynchronously
     * @param launchPath - Full path to the executable
     * @param args - Array of arguments
     * @param options - Options object or legacy callback
     * @param legacyStreamCallback - Legacy streaming callback (optional)
     * @example
     * hs.task.runAsync("/bin/echo", ["hi"]).then(r => console.log(r.stdout))
     * @returns The task's result
     */
    export function runAsync(launchPath: string, args: string[], options?: TaskOptions | TerminationCallback, legacyStreamCallback?: StreamCallback | null): Promise<TaskResult> {
        return new Promise<TaskResult>((resolve, reject) => {
            let stdout = '';
            let stderr = '';
            let environment: Record<string, string> | null = null;
            let workingDirectory: string | null = null;
            let onOutput: StreamCallback | null = null;
            let streamCallback: StreamCallback | null | undefined = null;

            // Handle legacy API: hs.task.runAsync(path, args, callback, streamCallback)
            if (typeof options === 'function') {
                const terminationCallback = options;
                streamCallback = legacyStreamCallback;

                // @ts-expect-error passes streamCallback in the `environment` slot of create(); behaviour unchanged here
                const task = hs.task.create.call(hs.task, launchPath, args, terminationCallback, streamCallback);
                task.start();
                return; // Legacy mode doesn't return a promise
            }

            // Modern API with options object
            if (options) {
                environment = options.environment || null;
                workingDirectory = options.workingDirectory || null;
                onOutput = options.onOutput || null;
            }

            // Create streaming callback that accumulates output
            // Always create this to capture stdout/stderr for the promise result
            streamCallback = function(stream: string, data: string) {
                if (stream === 'stdout') {
                    stdout += data;
                } else if (stream === 'stderr') {
                    stderr += data;
                }

                // Call user's onOutput callback if provided
                if (onOutput) {
                    onOutput(stream, data);
                }
            };

            // Create termination callback
            const terminationCallback = function(exitCode: number, reason: string) {
                const result: TaskResult = {
                    exitCode: exitCode,
                    stdout: stdout,
                    stderr: stderr,
                    reason: reason
                };

                // Reject promise on non-zero exit codes or abnormal termination
                if (exitCode !== 0 || (reason && reason !== 'exit')) {
                    reject(result);
                } else {
                    resolve(result);
                }
            };

            // Create and start the task
            const task = hs.task.create.call(hs.task, launchPath, args, terminationCallback, environment, streamCallback);

            if (workingDirectory) {
                task.workingDirectory = workingDirectory;
            }

            task.start();
        });
    }

    /**
     * Run a shell command asynchronously
     * @param command - Shell command to execute
     * @param options - Options (same as run)
     * @example
     * hs.task.shell("ls -la /tmp").then(r => console.log(r.stdout))
     * @returns The command's result
     */
    export function shell(command: string, options?: TaskOptions): Promise<TaskResult> {
        return hs.task.runAsync('/bin/sh', ['-c', command], options);
    }

    /**
     * Run multiple tasks in parallel
     * @param tasks - Array of task specifications: [{path, args, options}, ...]
     * @example
     * hs.task.parallel([
     *   ["/bin/echo", ["one"]],
     *   ["/bin/echo", ["two"]]
     * ]).then(results => console.log(results))
     * @returns Array of results
     */
    export function parallel(tasks: TaskSpec[]): Promise<TaskResult[]> {
        const promises = tasks.map(task =>
            hs.task.runAsync(task.path || task.launchPath!, task.args || [], task.options || {})
        );
        return Promise.all(promises);
    }

    /**
     * Run multiple tasks in sequence
     * @param tasks - Array of task specifications: [{path, args, options}, ...]
     * @returns Array of results
     */
    export async function sequence(tasks: TaskSpec[]): Promise<TaskResult[]> {
        const results: TaskResult[] = [];
        for (const task of tasks) {
            const result = await hs.task.runAsync(task.path || task.launchPath!, task.args || [], task.options || {});
            results.push(result);
        }
        return results;
    }

    /**
     * Create a task builder for fluent API
     * @param launchPath - Full path to the executable
     * @example
     *  const b = hs.task.builder().launchPath("/bin/echo").arguments(["hi"])
     *  b.build().start()
     * @returns A new task builder
     */
    export function builder(launchPath: string): TaskBuilder {
        return new TaskBuilder(launchPath);
    }

    // Exported for advanced users (hs.task.TaskBuilder)
    /**
     * TaskBuilder class for fluent task construction
     */
    export class TaskBuilder {
        /** @internal */
        declare launchPath: string;
        /** @internal */
        declare args: string[];
        /** @internal */
        declare env: Record<string, string> | null;
        /** @internal */
        declare cwd: string | null;
        /** @internal */
        declare outputCallback: StreamCallback | null;

        constructor(launchPath: string) {
            this.launchPath = launchPath;
            this.args = [];
            this.env = null;
            this.cwd = null;
            this.outputCallback = null;
        }

        /**
         * Add arguments
         * @param args - Arguments to add
         * @returns This builder, for chaining
         */
        withArgs(...args: string[]): TaskBuilder {
            this.args.push(...args);
            return this;
        }

        /**
         * Set environment variables
         * @param environment - Environment variables
         * @returns This builder, for chaining
         */
        withEnvironment(environment: Record<string, string>): TaskBuilder {
            this.env = environment;
            return this;
        }

        /**
         * Set working directory
         * @param directory - Working directory path
         * @returns This builder, for chaining
         */
        inDirectory(directory: string): TaskBuilder {
            this.cwd = directory;
            return this;
        }

        /**
         * Set output callback
         * @param callback - Output callback (stream, data) => {}
         * @returns This builder, for chaining
         */
        onOutput(callback: StreamCallback): TaskBuilder {
            this.outputCallback = callback;
            return this;
        }

        /**
         * Build and run the task
         * @returns The task's result
         */
        async run(): Promise<TaskResult> {
            const options = {
                environment: this.env,
                workingDirectory: this.cwd,
                onOutput: this.outputCallback
            };
            return hs.task.runAsync(this.launchPath, this.args, options);
        }

        /**
         * Build the task without running
         * @returns The created task, not yet started
         */
        build(): HSTask {
            let streamCallback: StreamCallback | null = null;
            if (this.outputCallback) {
                streamCallback = this.outputCallback;
            }

            const task = hs.task.create.call(hs.task, this.launchPath, this.args, null, this.env, streamCallback);

            if (this.cwd) {
                task.workingDirectory = this.cwd;
            }

            return task;
        }
    }
}
