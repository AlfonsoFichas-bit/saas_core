# frozen_string_literal: true

module Paginatable
  extend ActiveSupport::Concern

  DEFAULT_PAGE = 1
  DEFAULT_PER_PAGE = 25
  MAX_PER_PAGE = 100

  private

  def pagination_page
    page = params[:page].to_i
    page >= 1 ? page : DEFAULT_PAGE
  end

  def pagination_per_page
    raw = params[:per_page]
    return DEFAULT_PER_PAGE if raw.blank?

    per_page = raw.to_i
    return DEFAULT_PER_PAGE if per_page < 1

    [per_page, MAX_PER_PAGE].min
  end

  def paginate(scope)
    page = pagination_page
    per_page = pagination_per_page
    total_count = scope.count
    total_pages = total_count.zero? ? 0 : (total_count.to_f / per_page).ceil
    records = scope.offset((page - 1) * per_page).limit(per_page)

    response.set_header("X-Page", page.to_s)
    response.set_header("X-Per-Page", per_page.to_s)
    response.set_header("X-Total-Count", total_count.to_s)
    response.set_header("X-Total-Pages", total_pages.to_s)

    meta = {
      page: page,
      per_page: per_page,
      total_count: total_count,
      total_pages: total_pages
    }

    [records, meta]
  end
end
