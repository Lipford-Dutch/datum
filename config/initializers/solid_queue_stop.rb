# #134: when Solid Queue's worker in this process is asked to stop (a quit,
# a restart, a deploy), a BulkTask at work stops after its chunk and lets its
# lease go, well inside the worker's shutdown timeout, instead of being cut
# off holding it. The next server's boot goes on with it (ResumeTasksJob).
SolidQueue::Worker.on_stop { BulkTask.stopping! } if defined?(SolidQueue::Worker)
