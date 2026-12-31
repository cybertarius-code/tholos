# Qué ha ido mal con los jobs (US-0708), con lo que ya guarda Solid Queue: tareas
# programadas de las últimas 24 horas sin terminar y jobs fallidos por atender.
# Solo nombres, nunca argumentos: el resultado sale del servidor.
module Monitoring
  class Jobs
    WINDOW = 24.hours

    # except: la tarea que hace la comprobación, que a esa hora está a medias
    def initialize(except: nil)
      @except = except
    end

    def problems
      unfinished_tasks.map { |key| "sin terminar: #{key}" } + failed_jobs.map { |name, count| "fallidos: #{name} (#{count})" }
    end

    private
      def unfinished_tasks
        SolidQueue::RecurringTask.static.order(:key).reject { |task| task.class_name == @except || finished?(task) }.map(&:key)
      end

      def finished?(task)
        due_at = task.previous_time
        # Fuera de la ventana, o añadida o cambiada después de su última hora: no le tocaba
        return true if due_at < WINDOW.ago || task.updated_at > due_at

        SolidQueue::RecurringExecution.joins(:job).where(task_key: task.key, run_at: due_at)
          .where.not(solid_queue_jobs: { finished_at: nil }).exists?
      end

      def failed_jobs
        SolidQueue::FailedExecution.joins(:job).group("solid_queue_jobs.class_name").order("solid_queue_jobs.class_name").count
      end
  end
end
