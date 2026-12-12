from fossilai.acquire.smithsonian import parse_record, prefer_media_url


def test_prefer_jpeg_resource():
    media = {
        "content": "https://ids.si.edu/ids/deliveryService/id/abc",
        "resources": [
            {"label": "High-resolution TIFF", "url": "https://example.com/a.tif"},
            {"label": "High-resolution JPEG", "url": "https://example.com/a.jpg"},
        ],
    }
    assert prefer_media_url(media) == "https://example.com/a.jpg"


def test_parse_record_extracts_media():
    payload = {
        "id": "x",
        "title": "Trilobite",
        "url": "edanmdm:nmnhpaleo_1",
        "unitCode": "NMNHPALEO",
        "content": {
            "indexedStructured": {"scientific_name": ["Elrathia kingii"]},
            "descriptiveNonRepeating": {
                "record_ID": "nmnhpaleo_1",
                "record_link": "https://example.com/record",
                "data_source": "NMNH - Paleobiology",
                "metadata_usage": {"access": "CC0"},
                "online_media": {
                    "media": [
                        {
                            "id": "media:1",
                            "type": "Images",
                            "usage": {"access": "CC0"},
                            "content": "https://example.com/img.jpg",
                            "thumbnail": "https://example.com/thumb.jpg",
                        }
                    ]
                },
            },
        },
    }
    record = parse_record(payload)
    assert record.specimen_id == "nmnhpaleo_1"
    assert record.scientific_name == "Elrathia kingii"
    assert len(record.media) == 1
    assert record.media[0].license == "CC0"


def test_parse_record_handles_list_metadata_usage():
    payload = {
        "id": "y",
        "title": "Wood",
        "url": "edanmdm:nmnh_1",
        "content": {
            "descriptiveNonRepeating": {
                "record_ID": "nmnh_1",
                "metadata_usage": [{"access": "CC0"}],
                "online_media": {
                    "media": [
                        {
                            "id": "media:2",
                            "type": "Images",
                            "usage": [{"access": "CC0"}],
                            "content": "https://example.com/wood.jpg",
                        }
                    ]
                },
            }
        },
    }
    record = parse_record(payload)
    assert record.metadata_license == "CC0"
    assert record.media[0].license == "CC0"
