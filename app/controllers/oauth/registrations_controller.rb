module Oauth
  # RFC 7591 Dynamic Client Registration.
  #
  # The current MCP spec marks DCR as MAY and deprecated in favour of Client ID
  # Metadata Documents, but it is what deployed clients use today. Client
  # resolution is kept in one place so CIMD can be added as a second branch.
  class RegistrationsController < ActionController::API
    # Registration is unauthenticated by design, so without a limit anyone can
    # fill the applications table indefinitely.
    rate_limit to: 10, within: 5.minutes, with: -> { head(:too_many_requests) }

    def create
      redirect_uris = Array(params[:redirect_uris]).compact_blank
      return render_error("invalid_redirect_uri", "redirect_uris is required") if redirect_uris.empty?
      return render_error("invalid_redirect_uri", "Unsupported redirect URI") unless redirect_uris.all? { |u| valid_redirect_uri?(u) }

      application = Doorkeeper::Application.new(
        name: params[:client_name].presence || "MCP client",
        redirect_uri: redirect_uris.join("\n"),
        scopes: MetadataController::SCOPES.join(" "),
        # A client that cannot keep a secret must not be issued one, or it ends
        # up embedded in a distributed binary.
        confidential: params[:token_endpoint_auth_method].to_s != "none",
      )

      unless application.save
        return render_error("invalid_client_metadata", application.errors.full_messages.to_sentence)
      end

      render(json: registration_body(application, redirect_uris), status: :created)
    end

    private

    # Loopback http is allowed because native clients redirect to 127.0.0.1;
    # any other plaintext redirect would expose the authorization code.
    def valid_redirect_uri?(value)
      uri = URI.parse(value)
      return false if uri.fragment.present?

      uri.scheme == "https" || (uri.scheme == "http" && %w[127.0.0.1 ::1 localhost].include?(uri.host))
    rescue URI::InvalidURIError
      false
    end

    def registration_body(application, redirect_uris)
      {
        client_id: application.uid,
        client_id_issued_at: application.created_at.to_i,
        client_name: application.name,
        redirect_uris: redirect_uris,
        grant_types: %w[authorization_code refresh_token],
        response_types: [ "code" ],
        scope: application.scopes.to_s,
        token_endpoint_auth_method: application.confidential? ? "client_secret_basic" : "none"
      }.tap do |body|
        body[:client_secret] = application.plaintext_secret if application.confidential?
      end
    end

    def render_error(code, description)
      render(json: { error: code, error_description: description }, status: :bad_request)
    end
  end
end
