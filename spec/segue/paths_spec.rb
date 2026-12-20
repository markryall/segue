# frozen_string_literal: true

RSpec.describe Segue::Paths do
  describe ".daemon_socket" do
    it "puts the socket in the home directory" do
      expect(described_class.daemon_socket("/home/me/.segue")).to eq("/home/me/.segue/player.sock")
    end

    it "moves it to the temp directory when the home is too deep for a socket path" do
      deep = "/#{"nested/" * 20}.segue"

      path = described_class.daemon_socket(deep)

      expect(path).to start_with(Dir.tmpdir).and(end_with(".sock"))
      expect(path.bytesize).to be <= 103
    end

    it "gives each deep home a socket of its own" do
      one = described_class.daemon_socket("/#{"a/" * 60}one")
      two = described_class.daemon_socket("/#{"a/" * 60}two")

      expect(one).not_to eq(two)
    end
  end
end
