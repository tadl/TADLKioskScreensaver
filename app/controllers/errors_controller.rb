class ErrorsController < ApplicationController
  layout false

  def show
    @code = request.path_parameters.fetch(:code).to_i
    @message = Rack::Utils::HTTP_STATUS_CODES.fetch(@code)
    render :show, status: @code
  end
end
