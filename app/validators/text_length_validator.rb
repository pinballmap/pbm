class TextLengthValidator < ActiveModel::EachValidator
  # Browsers submit newlines as \r\n but count them as one character
  def self.too_long?(text, maximum)
    text.to_s.gsub("\r\n", "\n").length > maximum
  end

  def validate_each(record, attribute, value)
    return unless record.will_save_change_to_attribute?(attribute)

    record.errors.add(attribute, :too_long, count: options[:maximum]) if self.class.too_long?(value, options[:maximum])
  end
end
