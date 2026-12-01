class AgentReviewController < ApplicationController
  before_action :require_admin!

  def index
    @runs = AgentRun.recent.limit(10)
    @last_run = @runs.first
    @feedbacks = AgentFeedback.order(status: :asc, id: :desc).limit(100)
    @feedback = AgentFeedback.new(category: 'observacion')
  end

  def create_feedback
    @feedback = AgentFeedback.new(feedback_params.merge(status: 'activa'))
    if @feedback.save
      redirect_to agent_review_path, notice: 'Retroalimentación guardada. Se aplicará en la siguiente corrida.'
    else
      redirect_to agent_review_path, alert: @feedback.errors.full_messages.join(', ')
    end
  end

  def archive_feedback
    AgentFeedback.find(params[:id]).update!(status: 'archivada')
    redirect_to agent_review_path, notice: 'Retroalimentación archivada.'
  end

  private

    def feedback_params
      params.require(:agent_feedback).permit(:body, :category, :detention_capture_id)
    end
end
