require 'test_helper'

class RefTest < Minitest::Test
  def test_can_refer_to_subschemas_inside_hashes
    root = {
     'definitions' => {
        'bar' => {
          '$id' => '#bar',
          'type' => 'string'
        }
      },
      '$ref' => '#bar'
    }
    schema = JSONSchemer.schema(
      root
    )
    errors = schema.validate(42).to_a
    assert_equal(
      {
        'data' => 42,
        'data_pointer' => '',
        'schema' => root['definitions']['bar'],
        'schema_pointer' => '/definitions/bar',
        'root_schema' => root,
        'type' => 'string',
        'error' => 'value at root is not a string'
      },
      errors.first
    )
  end

  def test_can_refer_to_subschemas_inside_arrays
    root = {
     'allOf' => [{
        'if' => {
          '$id' => '#bar',
          'type' => 'string'
        }
      }],
      'properties' => {
        'a' => {
          'properties' => {
            'x' => { '$ref' => '#bar' }
          }
        }
      }
    }
    schema = JSONSchemer.schema(root)
    errors = schema.validate({ 'a' => { 'x' => 1 } }).to_a
    assert_equal(
      {
        'data' => 1,
        'data_pointer' => '/a/x',
        'schema' => root['allOf'].first['if'],
        'schema_pointer' => '/allOf/0/if',
        'root_schema' => root,
        'type' => 'string',
        'error' => 'value at `/a/x` is not a string'
      },
      errors.first
    )
  end

  def test_can_json_pointer_refer_to_subschemas_inside_unknown_arrays
    root = {
      'unknown' => [{ 'type' => 'string' }],
      'properties' => {
        'a' => {
          'properties' => {
            'x' => { '$ref' => '#/unknown/0' }
          }
        }
      }
    }
    schema = JSONSchemer.schema(root)
    errors = schema.validate({ 'a' => { 'x' => 1 } }).to_a
    assert_equal(
      {
        'data' => 1,
        'data_pointer' => '/a/x',
        'schema' => root['unknown'].first,
        'schema_pointer' => '/unknown/0',
        'root_schema' => root,
        'type' => 'string',
        'error' => 'value at `/a/x` is not a string'
      },
      errors.first
    )
  end

  def test_invalid_ref_pointer
    root = {
      '$ref' => '#/unknown/beyond',
      'unknown' => 'notahash'
    }
    schema = JSONSchemer.schema(root)
    assert_raises(JSONSchemer::InvalidRefPointer) { schema.validate({}) }
  end

  def test_can_refer_to_subschemas_in_hash_with_remote_pointer
    ref_schema = {
      '$id' => 'http://example.com/ref_schema.json',
      'definitions' => {
        'bar' => {
          '$id' => '#bar',
          'type' => 'string'
        }
      }
    }
    root = {
      'properties' => {
        'a' => {
          'properties' => {
            'x' => { '$ref' => 'http://example.com/ref_schema.json#bar' }
          }
        }
      }
    }
    schema = JSONSchemer.schema(
      root,
      ref_resolver: proc { ref_schema }
    )
    errors = schema.validate({ 'a' => { 'x' => 1 } }).to_a
    assert_equal(
      {
        'data' => 1,
        'data_pointer' => '/a/x',
        'schema' => ref_schema['definitions']['bar'],
        'schema_pointer' => '/definitions/bar',
        'root_schema' => ref_schema,
        'type' => 'string',
        'error' => 'value at `/a/x` is not a string'
      },
      errors.first
    )
  end

  def test_can_refer_to_multiple_subschemas_in_hash
    ref_schema = {
      '$id' => 'http://example.com/ref_schema.json',
      'definitions' => {
        'uuid' => {
           '$id' => "#uuid",
           'type' => 'string',
           'pattern' => "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
        }
      },
      'not' => {
        '$id' => '#bar',
        'allOf' => [{ "$ref" => "#uuid"}]
      }
    }
    root = {
      'properties' => {
        'a' => {
          'properties' => {
            'x' => { '$ref' => 'http://example.com/ref_schema.json#bar' }
          }
        }
      }
    }
    schema = JSONSchemer.schema(
      root,
      ref_resolver: proc { ref_schema }
    )
    errors = schema.validate({ 'a' => { 'x' => "1122-112" } }).to_a
    assert_equal(
      {
        'data' => "1122-112",
        'data_pointer' => '/a/x',
        'schema' => ref_schema['definitions']['uuid'],
        'schema_pointer' => '/definitions/uuid',
        'root_schema' => ref_schema,
        'type' => 'pattern',
        'error' => 'string at `/a/x` does not match pattern: ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      },
      errors.first
    )
  end

  def test_it_raises_for_invalid_file_uris
    schemas = Pathname.new(__dir__).join('schemas')
    assert_raises(JSONSchemer::InvalidFileURI) { JSONSchemer.schema(schemas.join('file_uri_ref_invalid_host.json')).valid?({}) }
    assert_raises(JSONSchemer::InvalidFileURI) { JSONSchemer.schema(schemas.join('file_uri_ref_invalid_scheme.json')).valid?({}) }
  end

  def test_it_handles_pathnames
    schema = JSONSchemer.schema(Pathname.new(__dir__).join('schemas', 'schema1.json'))
    assert_equal('required', schema.validate({ 'id' => 1 }).first.fetch('type'))
    assert_equal('required', schema.validate({ 'a' => 'abc' }).first.fetch('type'))
    assert_equal('string', schema.validate({ 'id' => 1, 'a' => 1 }).first.fetch('type'))
    assert(schema.valid?({ 'id' => 1, 'a' => 'abc' }))
  end

  def test_it_allows_custom_ref_resolver_with_pathnames
    count = 0
    schema = JSONSchemer.schema(
      Pathname.new(__dir__).join('schemas', 'schema1.json'),
      :ref_resolver => proc do |uri|
        count += 1
        true
      end
    )
    assert(schema.valid?({ 'id' => 1, 'a' => 'abc' }))
    assert_equal(2, count)
  end

  def test_it_raises_for_invalid_ref_resolution
    schema = JSONSchemer.schema(
      { '$ref' => 'http://example.com' },
      :ref_resolver => proc { |uri| nil }
    )
    assert_raises(JSONSchemer::InvalidRefResolution) { schema.valid?('value') }
  end

  def test_cached_ref_resolver
    schema = {
      'properties' => {
        'x' => { '$ref' => 'http://example.com/1' },
        'y' => { '$ref' => 'http://example.com/1' },
        'z' => { '$ref' => 'http://example.com/2' }
      }
    }
    data = { 'x' => '', 'y' => '', 'z' => '' }
    counts = Hash.new(0)
    ref_resolver = proc do |uri|
      counts[uri.to_s] += 1
      { 'type' => 'string' }
    end
    assert(JSONSchemer.schema(schema, :ref_resolver => ref_resolver).valid?(data))
    assert_equal(1, counts['http://example.com/1'])
    assert_equal(1, counts['http://example.com/2'])
    counts.clear
    assert(JSONSchemer.schema(schema, :ref_resolver => JSONSchemer::CachedRefResolver.new(&ref_resolver)).valid?(data))
    assert_equal(1, counts['http://example.com/1'])
    assert_equal(1, counts['http://example.com/2'])
    counts.clear
    assert(JSONSchemer.schema(schema, :ref_resolver => JSONSchemer::CachedResolver.new(&ref_resolver)).valid?(data))
    assert_equal(1, counts['http://example.com/1'])
    assert_equal(1, counts['http://example.com/2'])
  end

  def test_net_http_ref_resolver
    schemer = JSONSchemer.schema({ '$ref' => 'https://json-schema.org/draft/2020-12/schema' }, :ref_resolver => 'net/http')
    assert(schemer.valid?({ 'type' => 'string' }))
    refute(schemer.valid?({ 'type' => 1 }))
  end

  def test_it_handles_nested_refs
    schema = JSONSchemer.schema(Pathname.new(__dir__).join('schemas', 'nested_ref1.json'))
    assert(schema.valid?(1))
    refute(schema.valid?('1'))
  end

  def test_it_handles_json_pointer_refs_with_special_characters
    schema = JSONSchemer.schema({
      'type' => 'object',
      'properties' => { 'foo' => { '$ref' => '#/definitions/~1some~1%7Bid%7D'} },
      'definitions' => { '/some/{id}' => { 'type' => 'string' } }
    })
    assert(schema.valid?({ 'foo' => 'bar' }))
    refute(schema.valid?({ 'foo' => 1 }))
  end

  def test_it_handles_spaces_in_schema_path
    schema = JSONSchemer.schema(Pathname.new(__dir__).join('schemas', 'sp ce', 'sp ce.json'))
    assert schema.valid?('yes')
    refute schema.valid?(0)
  end

  def test_it_handles_windows_paths
    schema = JSONSchemer.schema(Pathname.new(__dir__).join('schemas', 'windows_path.json'))
    read = proc do |path|
      assert_equal('c:/not/a/real/path', path)
      '{ "type": "string" }'
    end
    File.stub(:read, read) do
      assert(schema.valid?('1'))
      refute(schema.valid?(1))
    end
  end

  def test_it_handles_base_uri_change_folder
    schema = JSONSchemer.schema(
      {
        '$id' => 'http://localhost:1234/draft2019-09/scope_change_defs1.json',
        'type' => 'object',
        'definitions' => {
          'baz' => {
            '$id' => 'baseUriChangeFolder/',
            'type' => 'array',
            'items' => {
              '$ref' => 'folderInteger.json'
            }
          }
        },
        'properties' => {
          'list' => {
            '$ref' => 'baseUriChangeFolder/'
          }
        }
      },
      :ref_resolver => proc do |uri|
        assert_equal(URI('http://localhost:1234/draft2019-09/baseUriChangeFolder/folderInteger.json'), uri)
        '{ "type": "integer" }'
      end
    )
    assert(schema.valid?({ 'list' => [1] }))
    refute(schema.valid?({ 'list' => ['a'] }))
  end

  def test_it_handles_base_uri_change_folder_in_subschema
    schema = JSONSchemer.schema(
      {
        '$id' => 'http://localhost:1234/draft2019-09/scope_change_defs2.json',
        'type' => 'object',
        'definitions' => {
          'baz' => {
            '$id' => 'baseUriChangeFolderInSubschema/',
            'definitions' => {
              'bar' => {
                'type' => 'array',
                'items' => {
                  '$ref' => 'folderInteger.json'
                }
              }
            }
          }
        },
        'properties' => {
          'list' => {
            '$ref' => 'baseUriChangeFolderInSubschema/#/definitions/bar'
          }
        }
      },
      :ref_resolver => proc do |uri|
        assert_equal(URI('http://localhost:1234/draft2019-09/baseUriChangeFolderInSubschema/folderInteger.json'), uri)
        '{ "type": "integer" }'
      end
    )
    assert(schema.valid?({ 'list' => [1] }))
    refute(schema.valid?({ 'list' => ['a'] }))
  end

  def test_it_handles_relative_base_uri_json_pointer_ref
    refs = {
      'relative' => {
        'definitions' => {
          'foo' => {
            'type' => 'integer'
          }
        },
        'properties' => {
          'bar' => {
            '$ref' => '#/definitions/foo'
          }
        }
      }
    }
    schema = JSONSchemer.schema(
      { '$ref' => 'relative' },
      :ref_resolver => proc { |uri| refs[uri.path.delete_prefix('/')] }
    )
    assert(schema.valid?({ 'bar' => 1 }))
    refute(schema.valid?({ 'bar' => '1' }))
  end

  def test_exclusive_ref_supports_definitions
    schema = JSONSchemer.schema({
      '$schema' => 'http://json-schema.org/draft-07/schema#',
      '$ref' => '#yah',
      'definitions' => {
        'yah' => {
          '$id' => '#yah',
          'type' => 'integer'
        }
      }
    })
    assert(schema.valid?(1))
    refute(schema.valid?('1'))
  end

  def test_exclusive_ref_supports_definitions_with_id_and_json_pointer
    schema = JSONSchemer.schema({
      '$schema' => 'http://json-schema.org/draft-07/schema#',
      '$id' => 'https://example.com/schema',
      '$ref' => '#/definitions/yah',
      'definitions' => {
        'yah' => {
          '$id' => '#yah',
          'type' => 'integer'
        }
      }
    })
    assert(schema.valid?(1))
    refute(schema.valid?('1'))
  end

  def test_keyword_ref
    schemer = JSONSchemer.schema({
      '$ref' => '#/items',
      'items' => {
        'type' => 'integer'
      }
    })
    assert(schemer.valid?(1))
    refute(schemer.valid?('1'))
  end

  def test_nested_keyword_ref
    schemer = JSONSchemer.schema({
      '$ref' => '#/items/not',
      'items' => {
        'not' => {
          'type' => 'integer'
        }
      }
    })
    assert(schemer.valid?(1))
    refute(schemer.valid?('1'))

    schemer = JSONSchemer.schema({
      '$ref' => '#/properties/a',
      'properties' => {
        'a' => {
          'type' => 'integer'
        }
      }
    })
    assert(schemer.valid?(1))
    refute(schemer.valid?('1'))
  end

  def test_complex_nested_keyword_ref
    schemer = JSONSchemer.schema({
      '$ref' => '#/definitions/a/allOf/0/items/properties/b/unknown-array/0/unknown-hash/c',
      'definitions' => {
        'a' => {
          'allOf' => [
            {
              'items' => {
                'properties' => {
                  'b' => {
                    'unknown-array' => [
                      {
                        'unknown-hash' => {
                          'c' => {
                            'type' => 'integer'
                          }
                        }
                      }
                    ]
                  }
                }
              }
            }
          ]
        }
      }
    })
    assert(schemer.valid?(1))
    refute(schemer.valid?('1'))
  end

  def test_non_schema_ref_pointer
    schemer = JSONSchemer.schema({
      '$ref' => '#/allOf',
      'allOf' => [true]
    })
    assert_raises(JSONSchemer::InvalidRefPointer) { schemer.valid?(1) }

    schemer = JSONSchemer.schema({
      '$ref' => '#/type/0',
      'type' => ['integer', 'string']
    })
    assert_raises(JSONSchemer::InvalidRefPointer) { schemer.valid?(1) }
  end

  def test_file_uri_resource_fragments
    schemer = JSONSchemer.schema({
      '$defs' => {
        'a1' => {
          '$id' => 'file:///a#one',
          'type' => 'string'
        },
        'a2' => {
          '$id' => 'file:///a#two',
          'type' => 'integer'
        }
      }
    })
    a1 = schemer.ref('file:///a#one')
    assert(a1.valid?('1'))
    refute(a1.valid?(1))
    a2 = schemer.ref('file:///a#two')
    assert(a2.valid?(1))
    refute(a2.valid?('1'))
  end

  def test_remote_document_is_resolved_once_per_root_schema
    calls = Hash.new(0)
    documents = {
      'http://example.com/remote.json' => {
        '$defs' => {
          'string' => { 'type' => 'string' },
          'integer' => { '$anchor' => 'int', 'type' => 'integer' },
          'nested' => { '$id' => 'http://example.com/nested.json', '$ref' => 'other.json' }
        }
      },
      'http://example.com/other.json' => { 'type' => 'boolean' }
    }
    ref_resolver = proc do |uri|
      calls[uri.to_s] += 1
      documents[uri.to_s]
    end
    schemer = JSONSchemer.schema(
      {
        'properties' => {
          'a' => { '$ref' => 'http://example.com/remote.json#/$defs/string' },
          'b' => { '$ref' => 'http://example.com/remote.json#/$defs/string' },
          'c' => { '$ref' => 'http://example.com/remote.json#int' },
          'd' => { '$ref' => 'http://example.com/remote.json#/$defs/nested' },
          'e' => { '$ref' => 'http://example.com/remote.json' },
          'f' => { '$ref' => 'http://example.com/other.json' }
        }
      },
      :ref_resolver => ref_resolver
    )
    assert(schemer.valid?({ 'a' => 'x', 'b' => 'y', 'c' => 1, 'd' => true, 'e' => nil, 'f' => false }))
    assert_equal(
      ['/properties/a/$ref/type', '/properties/b/$ref/type', '/properties/c/$ref/type', '/properties/d/$ref/$ref/type', '/properties/f/$ref/type'],
      schemer.validate({ 'a' => 1, 'b' => 2, 'c' => 'x', 'd' => 3, 'e' => nil, 'f' => 4 }, :output_format => 'basic').fetch('errors').map { |error| error.fetch('keywordLocation') }.grep(/type/)
    )
    assert_equal({ 'http://example.com/remote.json' => 1, 'http://example.com/other.json' => 2 }, calls)
    remote_roots = %w[a b c d e].map { |property| schemer.ref("#/properties/#{property}").parsed.fetch('$ref').ref_schema.root }
    assert_equal(1, remote_roots.uniq(&:object_id).size)
    assert_same(remote_roots.first, schemer.ref('http://example.com/remote.json'))

    assert(JSONSchemer.schema({ '$ref' => 'http://example.com/remote.json#int' }, :ref_resolver => ref_resolver).valid?(1))
    assert_equal(2, calls.fetch('http://example.com/remote.json'))
  end

  def test_remote_document_is_built_again_for_a_different_meta_schema
    meta = {
      '$vocabulary' => {
        'https://json-schema.org/draft/2020-12/vocab/core' => true,
        'https://json-schema.org/draft/2020-12/vocab/applicator' => true,
        'https://json-schema.org/draft/2020-12/vocab/validation' => true
      },
      'unevaluatedProperties' => false
    }
    schemer = JSONSchemer.schema(
      { '$schema' => 'http://example.com/meta', '$ref' => 'http://example.com/meta' },
      :ref_resolver => proc { |_uri| meta }
    )
    assert(schemer.valid?({ 'extra' => 1 }))
    assert_equal(URI('http://example.com/meta'), schemer.ref('http://example.com/meta').meta_schema.base_uri)
  end

  def test_failed_remote_resolution_is_retried
    documents = [nil, { 'type' => 'string' }]
    schemer = JSONSchemer.schema({}, :ref_resolver => proc { |_uri| documents.shift })
    assert_raises(JSONSchemer::InvalidRefResolution) { schemer.ref('http://example.com/remote.json') }
    assert(schemer.ref('http://example.com/remote.json').valid?('x'))
    assert_empty(documents)
  end

  def test_mutually_recursive_remote_documents
    calls = Hash.new(0)
    documents = {
      'http://example.com/a.json' => {
        'type' => 'object',
        'properties' => { 'b' => { '$ref' => 'b.json' }, 'b2' => { '$ref' => 'b.json' } }
      },
      'http://example.com/b.json' => {
        'type' => 'array',
        'items' => { '$ref' => 'a.json' }
      }
    }
    schemer = JSONSchemer.schema(
      { 'properties' => { 'x' => { '$ref' => 'http://example.com/a.json' }, 'y' => { '$ref' => 'http://example.com/a.json' } } },
      :ref_resolver => proc { |uri| calls[uri.to_s] += 1; documents.fetch(uri.to_s) }
    )
    assert(schemer.valid?({ 'x' => { 'b' => [{ 'b' => [] }], 'b2' => [{}] }, 'y' => { 'b' => [{ 'b2' => [{}] }] } }))
    assert_equal({ 'http://example.com/a.json' => 3, 'http://example.com/b.json' => 2 }, calls)
    assert_equal(
      ['/properties/x/$ref/properties/b/$ref/items/$ref/properties/b/$ref/type', '/properties/y/$ref/properties/b2/$ref/items/$ref/type'],
      schemer.validate({ 'x' => { 'b' => [{ 'b' => 1 }] }, 'y' => { 'b2' => [1] } }, :output_format => 'basic').fetch('errors').map { |error| error.fetch('keywordLocation') }.grep(/type/)
    )
  end

  def test_shared_remote_document_uses_dynamic_scope_of_each_referrer
    calls = 0
    list = {
      '$id' => 'http://example.com/list.json',
      'type' => 'array',
      'items' => { '$dynamicRef' => '#item' },
      '$defs' => { 'default' => { '$dynamicAnchor' => 'item' } }
    }
    schemer = JSONSchemer.schema(
      {
        '$id' => 'http://example.com/root.json',
        'properties' => {
          'strings' => { '$ref' => '#/$defs/strings' },
          'integers' => { '$ref' => '#/$defs/integers' },
          'anything' => { '$ref' => 'list.json' }
        },
        '$defs' => {
          'strings' => {
            '$id' => 'strings.json',
            '$ref' => 'list.json',
            '$defs' => { 'item' => { '$dynamicAnchor' => 'item', 'type' => 'string' } }
          },
          'integers' => {
            '$id' => 'integers.json',
            '$ref' => 'list.json',
            '$defs' => { 'item' => { '$dynamicAnchor' => 'item', 'type' => 'integer' } }
          }
        }
      },
      :ref_resolver => proc { |_uri| calls += 1; list }
    )
    assert(schemer.valid?({ 'strings' => ['a'], 'integers' => [1], 'anything' => ['a', 1] }))
    assert_equal(
      ['/strings/0', '/integers/0'],
      schemer.validate({ 'strings' => [1], 'integers' => ['a'], 'anything' => [nil] }).map { |error| error.fetch('data_pointer') }
    )
    assert_equal(1, calls)
  end

  def test_remote_document_is_resolved_from_concurrent_threads
    calls = Queue.new
    remote = { '$defs' => { 'string' => { 'type' => 'string' } } }
    schemer = JSONSchemer.schema(
      { 'properties' => 8.times.to_h { |index| ["p#{index}", { '$ref' => 'http://example.com/remote.json#/$defs/string' }] } },
      :ref_resolver => proc { |_uri| calls << true; sleep(0.01); remote }
    )
    results = 8.times.map do |index|
      Thread.new { [schemer.valid?({ "p#{index}" => 'x' }), schemer.valid?({ "p#{index}" => 1 })] }
    end.map(&:value)
    assert_equal([[true, false]] * 8, results)
    assert_operator(calls.size, :<=, 8)
    assert(schemer.valid?(8.times.to_h { |index| ["p#{index}", 'x'] }))
    assert_operator(calls.size, :<=, 8)
    assert_same(schemer.ref('http://example.com/remote.json'), schemer.ref('http://example.com/remote.json'))
  end

  def test_nested_remote_resolution_is_retried_in_a_shared_document
    leaf_calls = 0
    resolver = proc do |uri|
      if uri.to_s == 'http://example.com/wrapper.json'
        { '$ref' => 'leaf.json#/$defs/string' }
      else
        leaf_calls += 1
        leaf_calls == 1 ? nil : { '$defs' => { 'string' => { 'type' => 'string' } } }
      end
    end
    schemer = JSONSchemer.schema(
      {
        '$id' => 'http://example.com/root.json',
        'properties' => {
          'a' => { '$ref' => 'wrapper.json' },
          'b' => { '$ref' => 'wrapper.json' }
        }
      },
      :ref_resolver => resolver
    )
    assert_raises(JSONSchemer::InvalidRefResolution) { schemer.valid?({ 'a' => 1 }) }
    refute(schemer.valid?({ 'b' => 1 }))
    refute(schemer.valid?({ 'a' => 1 }))
    assert(schemer.valid?({ 'a' => 'x', 'b' => 'x' }))
    assert_equal(2, leaf_calls)
  end
end
