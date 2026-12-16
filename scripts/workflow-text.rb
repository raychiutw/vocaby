#!/usr/bin/env ruby
# 把 workflow 解析成「只含真正會執行或生效的內容」的文字,給 check-*-workflow.sh 的 need／forbid 比對用:
#   ruby scripts/workflow-text.rb <workflow>
# 註解不會出現在輸出(YAML 解析時就丟掉),所以註解裡寫什麼都不影響守門;行號依 job、步驟的順序,可用來比先後。
# 輸出格式(每行一項,縮排只是排版):
#   trigger: push            觸發的事件;trigger-config push: {"branches":["main"],"paths-ignore":[…]}(JSON)
#   permissions: {"contents":"read"}
#   env KEY: value           workflow／job／步驟層 env
#   job ID                   之後依序是 job 的 runs-on／environment／if／uses／步驟
#   step: 名稱 / if: / uses: / with KEY: value / env KEY: value
# run 的內容不在這裡:由共用守門的 `scripts/workflow-guards.rb <檔> --print-commands` 提供(去掉 shell 註解的實際指令,行尾註解也不算),
# 兩者合在一起才是 check-*-workflow.sh 的 need／forbid 比對對象。
require "yaml"
require "json"

path = ARGV[0] or abort "用法:workflow-text.rb <workflow>"
begin
  doc = YAML.safe_load(File.read(path), aliases: false)
rescue Psych::Exception => e
  abort "#{path} 不是合法的 YAML:#{e.message}"
end
abort "#{path} 不是 mapping" unless doc.is_a?(Hash)

out = []
triggers = doc.key?("on") ? doc["on"] : doc[true]
case triggers
when Hash then triggers.each { |k, v| out << "trigger: #{k}"; out << "trigger-config #{k}: #{v.to_json}" }
when Array then triggers.each { |k| out << "trigger: #{k}" }
when String then out << "trigger: #{triggers}"
end
out << "permissions: #{doc['permissions'].to_json}"
(doc["env"] || {}).each { |k, v| out << "env #{k}: #{v}" }
(doc["jobs"] || {}).each do |id, job|
  out << "job #{id}"
  %w[runs-on environment if uses needs].each { |k| out << "#{k}: #{job[k].is_a?(String) ? job[k] : job[k].to_json}" if job.key?(k) }
  (job["with"] || {}).each { |k, v| out << "with #{k}: #{v}" }
  (job["env"] || {}).each { |k, v| out << "env #{k}: #{v}" }
  (job["steps"] || []).each do |s|
    out << "step: #{s['name'] || s['id']}"
    out << "if: #{s['if']}" if s.key?("if")
    out << "uses: #{s['uses']}" if s.key?("uses")
    (s["with"].is_a?(Hash) ? s["with"] : {}).each { |k, v| out << "with #{k}: #{v}" }
    (s["env"] || {}).each { |k, v| out << "env #{k}: #{v}" }
  end
end
puts out
