# frozen_string_literal: true

module Atlas
  # PathResolver looks up files in order of preference. A derived dataset searches its own
  # directory first, then each parent in turn, ending with the full dataset.
  #
  # For some simple operations, a resolver may be used in place of a Pathname. However, as it only
  # provides a small subset of Pathname features, it cannot act as a substitute when you would rely
  # on the semantics of `Pathname#to_s` or `Pathname#to_path`.
  #
  #   # This does not work, because `Pathname.glob` expects a string containing a single path.
  #   Pathname.glob(PathResolver.create('one', 'two'))
  class PathResolver
    include Comparable

    # Public: Creates a PathResolver for the given directory or directories.
    #
    # Use a simple resolver for a single directory, and WithFallback for a chain.
    def self.create(preferred_dir, *fallback_dirs)
      fallback_dirs.compact!
      return new(preferred_dir) if fallback_dirs.empty?

      WithFallback.new(preferred_dir, *fallback_dirs)
    end

    delegate(
      :basename,
      :directory?,
      :exist?,
      :extname,
      :file?,
      :to_path,
      :to_s,
      to: :@path
    )

    def initialize(path)
      @path = Pathname.new(path)
    end

    def inspect
      "#<#{self.class.name}:#{@path}>"
    end

    def children(*args)
      @path.children(*args).map { |child| self.class.new(child) }
    end

    def glob(*args)
      @path.glob(*args)
    end

    def join(basename)
      self.class.new(resolve(basename))
    end

    def resolve(basename)
      @path.join(basename)
    end

    def ==(other)
      other.to_s == to_s
    end

    def <=>(other)
      to_s <=> other.to_s
    end

    # Keep the whole chain for directories so that each file can have a different nearest ancestor.
    class WithFallback
      include Comparable

      def initialize(preferred, fallback, *ancestors)
        @paths = [preferred, fallback, *ancestors].map { |path| Pathname.new(path) }
      end

      def preferred
        @paths.first
      end

      def fallback
        @paths.last
      end

      def inspect
        "#<#{self.class.name} paths=#{@paths.inspect}>"
      end

      def to_s
        (@paths.find(&:exist?) || fallback).to_s
      end

      def ==(other)
        other.is_a?(self.class) && @paths == other.paths
      end

      def <=>(other)
        to_s <=> other.to_s
      end

      # Public: Create a Pathname to the file at `basename`.
      #
      # Return the nearest match, or the path in the last directory if no file exists.
      #
      # Returns a Pathname.
      def resolve(basename)
        @paths.each do |dir|
          path = dir.join(basename)
          return path if path.exist?
        end

        fallback.join(basename)
      end

      # Public: Returns an array of children in the directories.
      #
      # Merge subdirectories with the same name and keep the nearest copy of each file.
      def children
        dirs = {}
        files = {}

        @paths.each do |dir|
          next unless dir.exist?

          dir.children.each do |child|
            if child.directory?
              (dirs[child.basename.to_s] ||= []).push(child)
            else
              files[child.basename.to_s] ||= child
            end
          end
        end

        dirs.each_value.map { |paths| PathResolver.create(*paths) } +
          files.each_value.map { |path| PathResolver.new(path) }
      end

      # Public: Combines the current path with a new basename.
      #
      # A file resolves to one path. A directory keeps all matching directories in order.
      def join(basename)
        path = resolve(basename)
        return PathResolver.new(path) unless path.directory?

        PathResolver.create(*@paths.map { |dir| dir.join(basename) }.select(&:directory?))
      end

      # Public: See `Pathname#glob`.
      #
      # For each relative path, keep only the nearest match.
      #
      # Returns an array of Pathnames.
      def glob(pattern)
        paths = {}

        @paths.reverse_each do |dir|
          dir.glob(pattern).each do |entry|
            paths[entry.relative_path_from(dir).to_s] = entry
          end
        end

        paths.values
      end

      def basename
        fallback.basename
      end

      def extname
        fallback.extname
      end

      # Public: Does the entry exist on disk?
      def exist?
        @paths.any?(&:exist?)
      end

      # Public: Returns if one of the paths exist and is a directory.
      def directory?
        @paths.any?(&:directory?)
      end

      # Public: Returns if one of the paths exist and is a file.
      def file?
        @paths.any?(&:file?)
      end

      def to_path
        raise NotImplementedError, "to_path is not supported on #{self.class.name}"
      end

      protected

      attr_reader :paths
    end
  end
end
