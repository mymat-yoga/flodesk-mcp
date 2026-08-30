module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :current_user, :signed_in?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  def current_user = Current.user

  def signed_in? = Current.session.present?

  def require_authentication
    resume_session || request_authentication
  end

  def resume_session
    Current.session = find_session_by_cookie
  end

  def find_session_by_cookie
    return if (id = cookies.signed[:session_id]).blank?

    Session.find_by(id: id)
  end

  def request_authentication
    redirect_to(root_path, alert: "Please sign in to continue.")
  end

  def start_new_session_for(user)
    session_record = user.sessions.create!(
      user_agent: request.user_agent,
      ip_address: request.remote_ip,
    )
    Current.session = session_record
    cookies.signed.permanent[:session_id] = {
      value: session_record.id,
      httponly: true,
      same_site: :lax,
      secure: Rails.env.production?
    }
  end

  def terminate_session
    Current.session&.destroy
    cookies.delete(:session_id)
    Current.session = nil
  end
end
